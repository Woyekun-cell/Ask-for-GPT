const assert=require('node:assert/strict');
const fs=require('node:fs'),path=require('node:path'),vm=require('node:vm');
const Layout=require('../content/pdf-layout.js');
const Security=require('../content/connection-security.js');
async function fixture(version='9.0.6'){
  const writes=[],loads=[];let dependencies,now=1000;
  const file={path:'/fixture',clone(){return {...this};},append(value){this.path+='/'+value;},exists:()=>true,isFile:()=>true,fileSize:240,isSymlink:()=>false,permissions:0o600};
  const register=target=>{target.AskGPTPDFLayout=Layout;target.AskGPTConnectionSecurity=Security;target.AskGPTPDFConnection=require('../content/pdf-connection.js');target.AskGPTPaperHTMLAppearance={create:()=>null};target.AskGPTInline={create(value){dependencies=value;assert.equal(typeof value.ensurePDFReady,'function');assert.equal(typeof value.ensureAskReady,'function');return {start(){}};}};};
  const scope={Date:{now:()=>now},Zotero:{version,initializationPromise:Promise.resolve(),uiReadyPromise:Promise.resolve(),File:{getResourceAsync:async url=>{assert.equal(url,'file:///fixture/content/inline.css');return 'fixture-css';},getContentsFromURLAsync:async()=>{throw Error('jar resources must not use HTTP.request');},putContentsAsync:async(file,value)=>writes.push({file,value:JSON.parse(value)})}},Services:{dirsvc:{get:()=>file},scriptloader:{loadSubScript(url,target){loads.push({url,target});register(target);},loadSubScriptWithOptions(url,options){loads.push({url,...options});register(options.target);}}},Components:{interfaces:{nsIFile:{}}},ChromeUtils:{},IOUtils:{},setTimeout,clearTimeout};
  vm.runInNewContext(fs.readFileSync(path.join(__dirname,'../bootstrap.js'),'utf8'),scope,{filename:'bootstrap.js'});
  await scope.startup({rootURI:'file:///fixture/',id:'fixture'},0);return {writes,loads,report:dependencies.reportDiagnostic,advance:value=>{now+=value;}};
}
(async()=>{
  const f=await fixture(),secret='PRIVATE_PDF_TEXT_TOKEN_URL';
  assert.equal(f.loads.length,39);assert(f.loads.every(call=>call.ignoreCache===true));
  assert.equal(new Set(f.loads.map(call=>call.target)).size,1);assert(f.loads.every(call=>call.url.startsWith('file:///fixture/content/')));
  const stacked=f.loads.findIndex(call=>call.url.endsWith('/pdf-stacked-view.js'));
  assert(stacked>0&&stacked<f.loads.findIndex(call=>call.url.endsWith('/pdf-native-view.js')));
  assert(f.loads.findIndex(call=>call.url.endsWith('/pdf-layout.js'))<f.loads.findIndex(call=>call.url.endsWith('/inline.js')));
  assert.deepEqual(f.loads.slice(-12).map(call=>call.url.split('/').pop()),
    ['paper-reading-actions.js','paper-command-parser.js','paper-topic.js','paper-commands.js','paper-outline.js','paper-chat-panel.js','paper-supplements.js','paper-html-version.js','paper-html-appearance.js',
     'paper-native-menu.js','paper-supplement-panel.js','inline.js']);
  process.stdout.write('PASS every owned startup module bypasses stale compiled script caches in order\n');
  const v10=await fixture('10.0.7');assert.equal(v10.loads.length,f.loads.length);
  process.stdout.write('PASS Zotero 10 loads the same owned modules\n');
  await f.report('output',{name:'Error',code:'compatibility',errorDetail:'nativePaint',message:secret,promise:secret});
  await f.report('nativeResourcesReleased',{name:'NativeResourceDiagnostic',code:'rendered',resourceNumbers:{parentListeners:1,mediaListeners:1,pendingTimers:0,destroyRequests:1,text:secret}});
  let value=f.writes.at(-1).value;
  assert.equal(value.recentRecords.length,2);assert.equal(value.recentRecords[0].errorDetail,'nativePaint');
  assert(!JSON.stringify(f.writes).includes(secret));assert.equal(value.recentRecords[0].recentRecords,undefined);
  process.stdout.write('PASS output phase survives later cleanup without private message fields\n');
  for(let i=0;i<20;i++)await f.report('nativeInitialized');
  value=f.writes.at(-1).value;assert.equal(value.recentRecords.length,12);assert(value.recentRecords.every(row=>row.stage==='nativeInitialized'));
  process.stdout.write('PASS PDF diagnostic history stays bounded to twelve sanitized records\n');
  await f.report('figurePreviewTiming',{code:'rendered',previewNumbers:{openMilliseconds:50,renderMilliseconds:1,snapshot:1}});
  value=f.writes.at(-1).value;assert.equal(value.recentRecords.length,1);assert.equal(value.recentRecords[0].stage,'figurePreviewTiming');
  await f.report('output',{code:'compatibility',errorDetail:'nativeInitialize'});
  value=f.writes.at(-1).value;assert.equal(value.recentRecords.length,12);assert(!value.recentRecords.some(row=>row.stage.startsWith('figure')));
  assert(f.writes.at(-1).file.endsWith('/pdf-inline-diagnostic.json'));assert(f.writes.at(-2).file.endsWith('/figure-preview-diagnostic.json'));
  process.stdout.write('PASS PDF and figure histories stay in separate existing local files\n');
  f.advance(125);await f.report('jobReady');const first=f.writes.at(-1).value;
  f.advance(75);await f.report('outputReady');value=f.writes.at(-1).value;
  assert.equal(first.elapsedMilliseconds,125);assert.equal(value.elapsedMilliseconds,200);assert.equal(value.recentRecords.at(-2).elapsedMilliseconds,125);
  assert(!JSON.stringify(f.writes).includes(secret));
  process.stdout.write('PASS local phase timing uses only elapsed milliseconds and survives queued diagnostic writes\n');
  await f.report('figureOperatorShape',{figureNumbers:{glyphCount:234,glyphSource:1,modelCached:1,text:secret}});
  value=f.writes.at(-1).value;assert.equal(value.figureNumbers.glyphCount,234);assert.equal(value.figureNumbers.glyphSource,1);assert.equal(value.figureNumbers.modelCached,1);
  await f.report('figureOperatorShape',{figureNumbers:{glyphCount:Infinity,glyphSource:3,modelCached:2}});
  value=f.writes.at(-1).value;assert.equal(value.figureNumbers.glyphCount,-1);assert.equal(value.figureNumbers.glyphSource,-1);assert.equal(value.figureNumbers.modelCached,-1);assert(!JSON.stringify(f.writes).includes(secret));
  process.stdout.write('PASS figure text-readiness diagnostics retain only bounded counts and fixed source flags\n');
})().catch(error=>{console.error(error);process.exitCode=1;});
