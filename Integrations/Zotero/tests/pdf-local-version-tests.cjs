const assert=require('node:assert/strict'),fs=require('node:fs'),os=require('node:os'),path=require('node:path'),crypto=require('node:crypto');
const modulePath=path.join(__dirname,'../content/pdf-local-version.js');
const Local=fs.existsSync(modulePath)?require(modulePath):{};
const sha=file=>crypto.createHash('sha256').update(fs.readFileSync(file)).digest('hex');
let checks=0;async function check(name,fn){await fn();checks++;console.log('PASS '+name);}
function fixture(){
 assert.equal(typeof Local.create,'function');
 const root=fs.mkdtempSync(path.join(os.tmpdir(),'askgpt-local-version-')),prefs=new Map(),items=new Map(),imports=[],byteReads=[],hashReads=[];
 class File{constructor(value){this.path=value;}clone(){return new File(this.path);}QueryInterface(){return this;}append(value){this.path=path.join(this.path,value);}exists(){return fs.existsSync(this.path)||!!fs.lstatSync(this.path,{throwIfNoEntry:false})?.isSymbolicLink();}isSymlink(){return fs.lstatSync(this.path).isSymbolicLink();}isDirectory(){return fs.statSync(this.path).isDirectory();}isFile(){return fs.statSync(this.path).isFile();}get fileSize(){return fs.statSync(this.path).size;}get leafName(){return path.basename(this.path);}get directoryEntries(){let entries=fs.readdirSync(this.path).map(n=>new File(path.join(this.path,n)));return {hasMoreElements:()=>entries.length>0,getNext:()=>entries.shift()};}}
 function item(id,key,file,parentID=10){const value={id,key,libraryID:1,parentID,deleted:false,isAttachment:()=>true,attachmentContentType:'application/pdf',getFilePathAsync:async()=>file,getField:()=>key==='SOURCE01'?'Paper':'中文译文'};items.set(id,value);return value;}
 const sourcePath=path.join(root,'original.pdf');fs.writeFileSync(sourcePath,'%PDF-1.7\noriginal');const source=item(1,'SOURCE01',sourcePath);
 const parent={id:10,getAttachments:()=>[...items.values()].filter(v=>v.parentID===10).map(v=>v.id)};items.set(10,parent);
 const Zotero={Items:{get:id=>items.get(id),getByLibraryAndKey:(library,key)=>[...items.values()].find(v=>v.libraryID===library&&v.key===key)},Prefs:{get:key=>prefs.get(key),set:(key,value)=>prefs.set(key,value)},File:{pathToFile:value=>new File(value),getValidFileName:value=>value.replaceAll('/','-')},Attachments:{async importFromFile(options){imports.push(options);const dest=path.join(root,'imported-'+imports.length+'.pdf');fs.copyFileSync(options.file,dest);return item(20+imports.length,'TARGET0'+imports.length,dest,options.parentItemID);}}};
 const deps={Zotero,Services:{dirsvc:{get:()=>new File(root)}},Components:{interfaces:{nsIFile:{}}},IOUtils:{readUTF8:file=>fs.promises.readFile(file,'utf8'),async read(file){byteReads.push(file);return fs.promises.readFile(file);}},hashFile:file=>{hashReads.push(file.path);return sha(file.path);}};
 const jobs=path.join(root,'Library/Application Support/AskGPTReader/PDFLayout/jobs');fs.mkdirSync(jobs,{recursive:true});
 function cache({pages=[0,1],target='zh-Hans',sourceLanguage='en',extra={},text='',id=crypto.randomBytes(16).toString('hex')}={}){const dir=path.join(jobs,id);fs.mkdirSync(dir);const mono=path.join(dir,'mono.pdf');fs.writeFileSync(mono,'%PDF-1.7\ntranslated '+target+text);const metadata={schema:1,state:'complete',babeldoc:'0.6.4',sourceSHA256:sha(sourcePath),sourcePages:pages,pageCount:2,source:sourceLanguage,target,outputs:{mono:{sha256:sha(mono),bytes:fs.statSync(mono).size}},...extra};fs.writeFileSync(path.join(dir,'cache.json'),JSON.stringify(metadata));return {dir,mono,metadata};}
 return {root,Zotero,source,sourcePath,items,imports,prefs,cache,item,byteReads,hashReads,store:Local.create(deps),deps,close:()=>fs.rmSync(root,{recursive:true,force:true})};
}

function sidecar(cache,extra={}){
 const value={schema:1,coordinateSpace:'pdf',granularity:'paragraph',sourceSHA256:cache.metadata.sourceSHA256,
  sourcePages:[0,1],pageCount:2,pages:[{sourcePage:0,outputPage:0,paragraphs:[]},{sourcePage:1,outputPage:1,paragraphs:[]}],...extra};
 const body=JSON.stringify(value),digest=crypto.createHash('sha256').update(body).digest('hex'),name='alignment-'+digest+'.json';
 const file=path.join(cache.dir,name);fs.writeFileSync(file,body);
 cache.metadata.alignmentFile=name;cache.metadata.alignment={sha256:digest,bytes:Buffer.byteLength(body)};
 fs.writeFileSync(path.join(cache.dir,'cache.json'),JSON.stringify(cache.metadata));
 return {value,file};
}
(async()=>{
 await check('complete cached translation imports once and subsequent opens use the native attachment without engine calls',async()=>{const f=fixture();try{const c=f.cache();const first=await f.store.find({itemID:1},'en-zh');assert.equal(first.id,21);assert.equal(f.imports.length,1);assert.equal(f.imports[0].parentItemID,10);assert.match(f.imports[0].title,/中文译文/);assert.equal(sha(await first.getFilePathAsync()),c.metadata.outputs.mono.sha256);fs.renameSync(c.dir,c.dir+'-retained');assert.equal((await f.store.find({itemID:1},'en-zh')).id,21);assert.equal(f.imports.length,1);assert.equal((await f.store.find({itemID:first.id},'en-zh')).id,first.id);assert.equal(fs.readFileSync(f.sourcePath,'utf8'),'%PDF-1.7\noriginal');}finally{f.close();}});
 await check('existing sibling Chinese PDF is reused by bytes and an already translated active attachment stays native',async()=>{const f=fixture();try{const c=f.cache(),target=f.item(2,'EXISTING',c.mono);assert.equal((await f.store.find({itemID:1},'en-zh')).id,2);assert.equal((await f.store.find({itemID:2},'en-zh')).id,2);assert.equal(f.imports.length,0);}finally{f.close();}});
 await check('multiple historical full caches prefer the existing native Chinese attachment before importing another',async()=>{const f=fixture();try{f.cache({id:'0'.repeat(32),text:'old'});const current=f.cache({id:'f'.repeat(32),text:'current'});f.item(2,'EXISTING',current.mono);const result=await f.store.find({itemID:1},'en-zh');assert.equal(result.id,2);assert.equal(f.imports.length,0);}finally{f.close();}});
 await check('page-only, wrong-language, changed bytes and symlink caches never become whole Chinese attachments',async()=>{for(const kind of ['partial','direction','modified','symlink']){const f=fixture();try{const c=f.cache(kind==='partial'?{pages:[0]}:kind==='direction'?{target:'en',sourceLanguage:'zh-Hans'}:{});if(kind==='modified')fs.appendFileSync(c.mono,'changed');if(kind==='symlink'){fs.renameSync(c.mono,c.mono+'.retained');fs.symlinkSync(c.mono+'.retained',c.mono);}assert.equal(await f.store.find({itemID:1},'en-zh'),null);assert.equal(f.imports.length,0);}finally{f.close();}}});
 await check('parallel requests deduplicate imports and changed source does not reopen stale translated attachment',async()=>{const f=fixture();try{f.cache();const result=await Promise.all([f.store.find({itemID:1},'en-zh'),f.store.find({itemID:1},'en-zh')]);assert.equal(result[0].id,result[1].id);assert.equal(f.imports.length,1);fs.appendFileSync(f.sourcePath,'source changed');assert.equal(await f.store.find({itemID:1},'en-zh'),null);}finally{f.close();}});
 await check('missing translated attachment is recreated from verified cache and import failures publish no link',async()=>{const f=fixture();try{f.cache();const first=await f.store.find({itemID:1},'en-zh');first.deleted=true;assert.notEqual((await f.store.find({itemID:1},'en-zh')).id,first.id);f.prefs.clear();for(const item of f.items.values())if(item.id>20)item.deleted=true;f.Zotero.Attachments.importFromFile=async()=>{throw Error('readonly library');};await assert.rejects(f.store.find({itemID:1},'en-zh'));assert.equal(f.prefs.size,0);}finally{f.close();}});
 await check('load supplies the saved attachment bytes and matching complete job for the existing split reader',async()=>{const f=fixture();try{const c=f.cache();const saved=await f.store.find({itemID:1});fs.writeFileSync(c.mono,'%PDF-1.7\ncache replaced');const loaded=await f.store.load({itemID:1});assert.equal(loaded.item.id,saved.id);assert.equal(Buffer.from(loaded.output).toString(),'%PDF-1.7\ntranslated zh-Hans');assert.equal(loaded.job.id,path.basename(c.dir));assert.deepEqual(loaded.job.sourcePages,[0,1]);assert.deepEqual(await f.store.load({itemID:saved.id}),{alreadyTranslated:true});}finally{f.close();}});
 await check('legacy full PDF without alignment metadata is explicitly page geometry only after exact byte binding',async()=>{const f=fixture();try{const c=f.cache({extra:{revision:'pdf-layout-gpt-v3'}});const result=await f.store.load({itemID:1});assert.equal(result.alignmentKnownMissing,true);assert.equal(result.job.id,path.basename(c.dir));assert.equal(sha(await result.item.getFilePathAsync()),c.metadata.outputs.mono.sha256);assert.equal(f.imports.length,1);}finally{f.close();}});
 await check('valid alignment metadata keeps the modern mapping path and malformed metadata grants no semantic proof',async()=>{for(const valid of [true,false]){const f=fixture();try{f.cache({extra:{revision:'pdf-layout-gpt-v7-context-paragraph',alignment:{sha256:valid?'a'.repeat(64):'invalid',bytes:1024}}});const result=await f.store.load({itemID:1});assert.equal(result.alignmentKnownMissing===true,!valid);}finally{f.close();}}});
 await check('an exact existing legacy Chinese attachment never borrows another translated PDF or its alignment',async()=>{const f=fixture();try{const old=f.cache({id:'0'.repeat(32),text:'old',extra:{revision:'pdf-layout-gpt-v3'}}),modern=f.cache({id:'f'.repeat(32),text:'different',extra:{alignment:{sha256:'a'.repeat(64),bytes:1024}}});const selected=f.item(2,'EXISTING',old.mono);const result=await f.store.load({itemID:1});assert.equal(result.item.id,selected.id);assert.equal(result.job.id,path.basename(old.dir));assert.equal(result.alignmentKnownMissing,true);assert.notEqual(sha(await result.item.getFilePathAsync()),modern.metadata.outputs.mono.sha256);assert.equal(f.imports.length,0);}finally{f.close();}});
 await check('verified local versions expose exact source and selected target enrollment binding without another translation',async()=>{const f=fixture();try{const c=f.cache({extra:{revision:'pdf-layout-gpt-v3'}});const result=await f.store.load({itemID:1});assert.equal(result.sourceSHA256,c.metadata.sourceSHA256);assert.deepEqual(result.alignmentBinding,{sourceLanguage:'en',targetLanguage:'zh-Hans',targetSHA256:c.metadata.outputs.mono.sha256,targetBytes:c.metadata.outputs.mono.bytes});assert.equal(result.output.byteLength,result.alignmentBinding.targetBytes);}finally{f.close();}});
 await check('metadata-only lookup binds PDFs by streamed hashes and loads only the sidecar until PDF is requested',async()=>{
  const f=fixture();try{
   const c=f.cache(),alignment=sidecar(c),saved=await f.store.find({itemID:1}),savedPath=await saved.getFilePathAsync();
   f.hashReads.length=0;
   const result=await f.store.load({itemID:1},'en-zh',{textOnly:true});
   assert.equal(result.item,saved);assert.equal(result.output,undefined);assert.equal(result.job.id,path.basename(c.dir));
   assert.deepEqual(f.byteReads,[]);assert.deepEqual(f.hashReads,[f.sourcePath,savedPath]);
   assert.deepEqual(await result.readAlignment(),alignment.value);assert.deepEqual(f.byteReads,[alignment.file]);
   assert.equal(Buffer.from(await result.readOutput()).toString(),'%PDF-1.7\ntranslated zh-Hans');assert.deepEqual(f.byteReads,[alignment.file,savedPath]);
   fs.writeFileSync(savedPath,'%PDF-1.7\nTRANSLATED zh-Hans');
   await assert.rejects(result.readOutput(),/local_version_changed/);
  }finally{f.close();}
 });
 await check('local alignment reads recheck the current manifest and reject mismatched files or binding',async()=>{
  const f=fixture();try{
   const c=f.cache(),result=await f.store.load({itemID:1},'en-zh',{textOnly:true});
   assert.equal(await result.readAlignment(),null);
   const first=sidecar(c);assert.deepEqual(await result.readAlignment(),first.value);
   const second=sidecar(c,{granularity:'sentence',sentencePages:[0]});assert.deepEqual(await result.readAlignment(),second.value);
   fs.writeFileSync(second.file,JSON.stringify(second.value).replace('sentence','SENTENCE'));
   assert.equal(await result.readAlignment(),null);
   sidecar(c,{sourceSHA256:'b'.repeat(64)});assert.equal(await result.readAlignment(),null);
   sidecar(c,{targetSHA256:'b'.repeat(64)});assert.equal(await result.readAlignment(),null);
   const third=sidecar(c);
   fs.appendFileSync(third.file,' ');
   assert.equal(await result.readAlignment(),null);
   sidecar(c);
   fs.renameSync(third.file,third.file+'.real');
   fs.symlinkSync(third.file+'.real',third.file);
   assert.equal(await result.readAlignment(),null);
   fs.unlinkSync(third.file);
   sidecar(c);
   c.metadata.alignmentFile='../'+path.basename(third.file);
   fs.writeFileSync(path.join(c.dir,'cache.json'),JSON.stringify(c.metadata));
   assert.equal(await result.readAlignment(),null);
   sidecar(c);
   c.metadata.outputs.mono.sha256='b'.repeat(64);
   fs.writeFileSync(path.join(c.dir,'cache.json'),JSON.stringify(c.metadata));
   assert.equal(await result.readAlignment(),null);
  }finally{f.close();}
 });
 await check('text-only reuse of a translation still in the cache does not add a duplicate PDF attachment',async()=>{
  const f=fixture();try{
   const c=f.cache(),alignment=sidecar(c);
   const result=await f.store.load({itemID:1},'en-zh',{textOnly:true});
   assert.equal(result.item,null);assert.equal(f.imports.length,0);
   assert.deepEqual(await result.readAlignment(),alignment.value);
   assert.equal(Buffer.from(await result.readOutput()).toString(),'%PDF-1.7\ntranslated zh-Hans');
   assert.equal(f.imports.length,0);
  }finally{f.close();}
 });
 await check('only a linked repair with source and target hashes can open through the local repair path',async()=>{
  const f=fixture();try{
   const c=f.cache({extra:{revision:'pdf-layout-verified-repair-v1',repairedFromTargetSHA256:'a'.repeat(64)}});
   const expected=sidecar(c,{targetSHA256:c.metadata.outputs.mono.sha256});
   const saved=f.item(2,'EXISTING',c.mono);
   const key='extensions.askgpt-inline.localPDF.1.SOURCE01.en-zh';
   assert.equal(await f.store.loadRepair({itemID:1}),null);
   f.prefs.set(key,JSON.stringify({schema:1,sourceSHA256:c.metadata.sourceSHA256,
    targetSHA256:c.metadata.outputs.mono.sha256,targetKey:saved.key,verifiedRepair:true}));
   const verified=await f.store.loadRepair({itemID:1});
   assert.equal(verified.verifiedRepair,true);
   assert.equal(verified.item,saved);
   assert.deepEqual(await verified.readAlignment(),expected.value);
   sidecar(c);
   assert.equal(await verified.readAlignment(),null);
   assert.equal(f.imports.length,0);
  }finally{f.close();}
 });
 console.log(JSON.stringify({status:'PASS',checks}));
})().catch(error=>{console.error(error);process.exitCode=1;});
