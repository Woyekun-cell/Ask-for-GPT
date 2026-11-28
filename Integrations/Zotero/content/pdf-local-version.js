(function(root){
  'use strict';
  const PREFIX='extensions.askgpt-inline.localPDF.',MAX_PDF=450*1024*1024,MAX_ALIGNMENT=32*1024*1024;
  const REPAIR_REVISION='pdf-layout-verified-repair-v1';
  const digest=value=>typeof value==='string'&&/^[a-f0-9]{64}$/.test(value);
  function hasAlignmentMetadata(info){
    const value=info.alignment,name=info.alignmentFile??'alignment.json';
    return value&&typeof value==='object'&&!Array.isArray(value)&&digest(value.sha256)
      &&Number.isInteger(value.bytes)&&value.bytes>=5&&value.bytes<=MAX_ALIGNMENT
      &&(name==='alignment.json'||typeof name==='string'&&/^alignment-[a-f0-9]{64}\.json$/.test(name));
  }
  function create({Zotero,Services,Components,IOUtils,hashFile}={}){
    if(!Zotero?.Items?.get||!Zotero?.Attachments?.importFromFile||!Zotero?.File?.pathToFile||!IOUtils?.readUTF8)return null;
    const pending=new Map();
    function file(path){return Zotero.File.pathToFile(path);}
    function regular(value,maximum){return value.exists()&&!value.isSymlink()&&value.isFile()&&value.fileSize>0&&value.fileSize<=maximum;}
    function sha(value){
      if(hashFile)return hashFile(value);
      const stream=Components.classes['@mozilla.org/network/file-input-stream;1'].createInstance(Components.interfaces.nsIFileInputStream);
      try{
        stream.init(value,0x01,0o444,0);
        const hash=Components.classes['@mozilla.org/security/hash;1'].createInstance(Components.interfaces.nsICryptoHash);
        hash.init(hash.SHA256);hash.updateFromStream(stream,0xffffffff);
        return Array.from(hash.finish(false),c=>c.charCodeAt(0).toString(16).padStart(2,'0')).join('');
      }finally{stream.close();}
    }
    async function itemFile(item){
      if(!item||item.deleted||item.isAttachment?.()!==true||item.attachmentContentType!=='application/pdf')return null;
      const path=await item.getFilePathAsync();if(!path)return null;const value=file(path);
      return regular(value,MAX_PDF)?value:null;
    }
    function rootDirectory(){
      const value=Services.dirsvc.get('Home',Components.interfaces.nsIFile).clone();
      for(const part of ['Library','Application Support','AskGPTReader','PDFLayout','jobs']){
        value.append(part);if(!value.exists()||value.isSymlink()||!value.isDirectory())return null;
      }return value;
    }
    async function matchingItem(source,key,checksum){
      if(typeof key!=='string'||!/^[A-Z0-9]{8}$/.test(key))return null;
      const item=Zotero.Items.getByLibraryAndKey(source.libraryID,key);
      if(!item||item.libraryID!==source.libraryID||item.parentID!==source.parentID)return null;
      const saved=await itemFile(item);return saved&&sha(saved)===checksum?{item,saved,targetSHA:checksum}:null;
    }
    function remember(source,direction,sourceSHA,item,targetSHA){
      const value={schema:1,sourceSHA256:sourceSHA,targetSHA256:targetSHA,targetKey:item.key};
      Zotero.Prefs?.set(PREFIX+source.libraryID+'.'+source.key+'.'+direction,JSON.stringify(value),true);
      Zotero.Prefs?.set(PREFIX+item.libraryID+'.'+item.key+'.'+direction,JSON.stringify({...value,sourceSHA256:targetSHA}),true);
    }
    async function readCache(entry,target){
      if(!entry.exists()||entry.isSymlink()||!entry.isDirectory())return null;
      const metadata=entry.clone();metadata.append('cache.json');if(!regular(metadata,65536))return null;
      let info;try{info=JSON.parse(await IOUtils.readUTF8(metadata.path));}catch(_){return null;}
      const output=info?.outputs?.mono;
      if(info?.schema!==1||info.state!=='complete'||info.babeldoc!=='0.6.4'||info.target!==target
        ||info.source!==(target==='en'?'zh-Hans':'en')||!digest(info.sourceSHA256)
        ||!Number.isInteger(info.pageCount)||info.pageCount<1||info.pageCount>2000
        ||!Array.isArray(info.sourcePages)||info.sourcePages.length!==info.pageCount
        ||info.sourcePages.some((page,index)=>page!==index)||!digest(output?.sha256)
        ||!Number.isInteger(output.bytes)||output.bytes<5||output.bytes>MAX_PDF
        ||info.revision===REPAIR_REVISION&&(!digest(info.repairedFromTargetSHA256)
          ||info.repairedFromTargetSHA256===output.sha256||!hasAlignmentMetadata(info)))return null;
      return info;
    }
    async function* caches(target){
      const directory=rootDirectory();if(!directory)return;
      const entries=directory.directoryEntries;
      while(entries.hasMoreElements()){
        const entry=entries.getNext().QueryInterface(Components.interfaces.nsIFile);
        if(!/^[a-f0-9]{32}$/.test(entry.leafName))continue;
        const info=await readCache(entry,target);if(info)yield {entry,info};
      }
    }
    function savedBinding(source,direction){
      if(!source)return null;
      try{
        const raw=Zotero.Prefs?.get(PREFIX+source.libraryID+'.'+source.key+'.'+direction,true);
        return typeof raw==='string'&&raw.length<=4096?JSON.parse(raw):null;
      }catch(_){return null;}
    }
    async function findVersion(source,direction,textOnly){
      const input=await itemFile(source);if(!input)return null;
      const sourceSHA=sha(input),target=direction==='zh-en'?'en':'zh-Hans';
      const previous=savedBinding(source,direction);
      if(previous?.schema===1&&previous.sourceSHA256===sourceSHA&&digest(previous.targetSHA256)){
        const match=await matchingItem(source,previous.targetKey,previous.targetSHA256);if(match)return {source,sourceSHA,...match};
      }
      let selected=null;
      for await(const {entry,info} of caches(target)){
        const output=info.outputs?.mono;
        if(info.sourceSHA256!==sourceSHA&&output.sha256!==sourceSHA)continue;
        const mono=entry.clone();mono.append('mono.pdf');
        if(!regular(mono,MAX_PDF)||mono.fileSize!==output.bytes||sha(mono)!==output.sha256)continue;
        // Exported translations remain ordinary native PDFs, including when
        // the user clicks Translate while already reading that attachment.
        if(output.sha256===sourceSHA){
          remember(source,direction,sourceSHA,source,sourceSHA);
          return {source,sourceSHA,item:source,saved:input,targetSHA:sourceSHA};
        }
        const parent=source.parentID?Zotero.Items.get(source.parentID):null;
        for(const id of parent?.getAttachments?.()||[]){
          const candidate=Zotero.Items.get(id);if(!candidate||candidate.id===source.id)continue;
          const saved=await itemFile(candidate);
          if(saved&&candidate.libraryID===source.libraryID&&candidate.parentID===source.parentID
            &&saved.fileSize===output.bytes&&sha(saved)===output.sha256){
            remember(source,direction,sourceSHA,candidate,output.sha256);
            return {source,sourceSHA,item:candidate,saved,targetSHA:output.sha256};
          }
        }
        const modified=Number(entry.lastModifiedTime)||0;
        if(!selected||modified>selected.modified)selected={mono,output,modified};
      }
      if(!selected)return null;
      const {mono,output}=selected,parent=source.parentID?Zotero.Items.get(source.parentID):null;
      if(textOnly)return {source,sourceSHA,item:null,saved:mono,targetSHA:output.sha256};
      const suffix=target==='en'?'English translation':'中文译文';
      const title=String(parent?.getField?.('title')||source.getField('title')||'PDF').replace(/\.pdf$/i,'')+' - '+suffix;
      const options={file:mono.path,libraryID:source.libraryID,title,contentType:'application/pdf',
        fileBaseName:Zotero.File.getValidFileName(title).slice(0,180)};
      if(source.parentID)options.parentItemID=source.parentID;
      else options.collections=source.getCollections?.()||[];
      const item=await Zotero.Attachments.importFromFile(options),saved=await itemFile(item);
      if(!saved||sha(saved)!==output.sha256)throw Error('local_version_save_failed');
      remember(source,direction,sourceSHA,item,output.sha256);
      return {source,sourceSHA,item,saved,targetSHA:output.sha256};
    }
    function resolveVersion(reader,direction,textOnly=false){
      const source=reader?._item||Zotero.Items.get(reader?.itemID);
      if(!source||!Number.isSafeInteger(source.libraryID)||!/^[A-Z0-9]{8}$/.test(source.key)
        ||!['en-zh','zh-en'].includes(direction))return Promise.resolve(null);
      const key=source.libraryID+'.'+source.key+'.'+direction+(textOnly?'.text':'');
      if(pending.has(key))return pending.get(key);
      const task=findVersion(source,direction,textOnly).finally(()=>{if(pending.get(key)===task)pending.delete(key);});
      pending.set(key,task);return task;
    }
    async function readAlignment(reader,{jobID,pageCount,sourceSHA,sourceLanguage,targetLanguage,targetSHA256,targetBytes,verifiedRepair}){
      try{
        const entry=rootDirectory();if(!entry)return null;
        entry.append(jobID);
        // A newer sentence generation may have replaced both the sidecar and cache.json.
        const current=await readCache(entry,targetLanguage);
        if(!current||current.sourceSHA256!==sourceSHA||current.source!==sourceLanguage
          ||current.pageCount!==pageCount||current.outputs.mono.sha256!==targetSHA256
          ||verifiedRepair&&current.revision!==REPAIR_REVISION
          ||current.outputs.mono.bytes!==targetBytes||!hasAlignmentMetadata(current))return null;
        const {sha256,bytes}=current.alignment,name=current.alignmentFile??'alignment.json';
        if(name!=='alignment.json'&&name!=='alignment-'+sha256+'.json')return null;
        entry.append(name);
        if(!regular(entry,MAX_ALIGNMENT)||entry.fileSize!==bytes)return null;
        const contents=await IOUtils.read(entry.path,{maxBytes:bytes+1});if(contents.byteLength!==bytes)return null;
        const win=reader?._window||Zotero.getMainWindow?.()||Services?.appShell?.hiddenDOMWindow;
        const subtle=(win?.crypto||globalThis.crypto)?.subtle,Decoder=win?.TextDecoder||globalThis.TextDecoder;
        const hash=Array.from(new Uint8Array(await subtle.digest('SHA-256',contents)),c=>c.toString(16).padStart(2,'0')).join('');
        if(hash!==sha256)return null;
        const value=JSON.parse(new Decoder('utf-8',{fatal:true}).decode(contents));
        if(value?.schema!==1||value.coordinateSpace!=='pdf'||value.sourceSHA256!==sourceSHA
          ||(verifiedRepair||value.targetSHA256!==undefined||value.provenance==='pdf-glyph-candidates')&&value.targetSHA256!==targetSHA256
          ||value.pageCount!==pageCount||!Array.isArray(value.sourcePages)||value.sourcePages.length!==pageCount
          ||value.sourcePages.some((page,index)=>page!==index))return null;
        return value;
      }catch(_){return null;}
    }
    const api={async find(reader,direction='en-zh'){
      return (await resolveVersion(reader,direction))?.item??null;
    },async loadRepair(reader,direction='en-zh'){
      const source=reader?._item||Zotero.Items.get(reader?.itemID);
      if(savedBinding(source,direction)?.verifiedRepair!==true)return null;
      const result=await api.load(reader,direction,{textOnly:true});
      return result?.verifiedRepair||result?.alreadyTranslated?result:null;
    },async load(reader,direction='en-zh',{textOnly=false}={}){
      const version=await resolveVersion(reader,direction,textOnly);if(!version)return null;
      const {source,item,saved,sourceSHA,targetSHA}=version;
      if(item?.id===source.id)return {alreadyTranslated:true};
      const target=direction==='zh-en'?'en':'zh-Hans';
      for await(const {entry,info} of caches(target)){
        const targetBytes=info.outputs.mono.bytes;
        if(info.sourceSHA256!==sourceSHA||info.outputs.mono.sha256!==targetSHA||targetBytes!==saved.fileSize)continue;
        const job={id:entry.leafName,state:'complete',sourcePages:info.sourcePages,pageCount:info.pageCount};
        const alignmentBinding={sourceLanguage:info.source,targetLanguage:info.target,targetSHA256:targetSHA,targetBytes};
        const result={item,sourceSHA256:sourceSHA,alignmentBinding,...(!hasAlignmentMetadata(info)?{alignmentKnownMissing:true}:{}),job};
        const readOutput=async()=>{
          const translated=item?await itemFile(item):saved;
          if(!translated||!regular(translated,MAX_PDF)||translated.fileSize!==targetBytes)throw Error('local_version_changed');
          const output=await IOUtils.read(translated.path,{maxBytes:targetBytes+1});
          if(output.byteLength!==targetBytes||!regular(translated,MAX_PDF)||sha(translated)!==targetSHA)throw Error('local_version_changed');
          return output;
        };
        if(textOnly){
          const verifiedRepair=info.revision===REPAIR_REVISION;
          const proof={jobID:job.id,pageCount:job.pageCount,sourceSHA,...alignmentBinding,verifiedRepair};
          return {...result,...(verifiedRepair?{verifiedRepair}:{}),readOutput,readAlignment:()=>readAlignment(reader,proof)};
        }
        return {...result,output:await readOutput()};
      }
      // A saved PDF must not trigger a paid replacement job because its
      // original correspondence metadata is temporarily unavailable.
      throw Error('local_version_mapping_unavailable');
    }};return api;
  }
  const api={create};root.AskGPTPDFLocalVersion=api;if(typeof module!=='undefined')module.exports=api;
})(this);
