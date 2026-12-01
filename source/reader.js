(() => {
'use strict';
const $ = id => document.getElementById(id);
const all = (selector, root=document) => [...root.querySelectorAll(selector)];
const reduce = matchMedia('(prefers-reduced-motion: reduce)');
function read(key) { try { return localStorage.getItem(key); } catch { return null; } }
function save(key,value) { try { localStorage.setItem(key,value); return true; } catch { return false; } }
let locale = new URLSearchParams(location.search).get('lang') || read('ask-showcase-language') || 'en';
locale = locale === 'zh' ? 'zh' : 'en';
const t = (en,zh) => locale === 'zh' ? zh : en;
const node = (tag,txt,cls) => {const el=document.createElement(tag); if(txt!==undefined)el.textContent=txt;if(cls)el.className=cls;return el;};
const original = new Map(all('[data-zh]').map(el=>[el,el.textContent]));
const aria = new Map(all('[data-aria-zh]').map(el=>[el,el.getAttribute('aria-label')]));
function pressed(selector,value,attr) {all(selector).forEach(b=>b.setAttribute('aria-pressed',String(b.dataset[attr]===String(value))));}
function fade(el) {if(!reduce.matches){el.getAnimations().forEach(a=>a.cancel());el.animate([{opacity:.57,transform:'translateY(4px)'},{opacity:1,transform:'none'}],{duration:245,easing:'ease-out'});}}
function controlIcon(playing) {return '<svg viewBox="0 0 20 20" aria-hidden="true"><path d="'+(playing?'M5 4h3v12H5zm7 0h3v12h-3z':'M5 3.5v13l11-6.5z')+'"/></svg>';}
const lines=[
  ['The zebrafish atlas brings together evidence for signaling between cells.','这份斑马鱼图谱汇集了有关细胞间信号传递的证据。'],
  ['A ligand can bind to a receptor and trigger a response in a receiving cell.','配体可以与受体结合，使接收信号的细胞产生响应。'],
  ['The atlas records candidate pairs and the evidence behind them.','图谱记录了候选配对，以及支持这些配对的证据。']
];
const terms=[['signaling','信号传递','Communication through molecular signals.','细胞通过分子传递信息。'],['ligand','配体','A molecule that binds to a receptor.','与受体结合的分子。'],['candidate pairs','候选配对','Pairs prioritized for further study.','有待进一步研究的配对。']];
let mode='en', reverse=false, term=null;
function selectTerm(i) {
  term=i;all('[data-term]').forEach(b=>b.setAttribute('aria-pressed',String(+b.dataset.term===i)));
  $('definition').hidden=false;$('definition').replaceChildren(node('strong',terms[i][0]+' · '+terms[i][1]),document.createTextNode('　'+t(terms[i][2],terms[i][3])));fade($('definition'));
}
function languageLine(pair,lang,i,withTerm){
  const line=node('span');line.lang=lang;
  const k=lang==='en'?0:1, str=pair[k];
  if(withTerm){
    const key=terms[i][k],at=str.indexOf(key);
    if(at>=0){const btn=node('button',key,'term');btn.dataset.term=i;btn.onclick=()=>selectTerm(i);
      line.append(str.slice(0,at),btn,str.slice(at+key.length));return line;}
  }
  line.textContent=str;return line;
}
function drawInline(){
 all('[data-guide]').forEach(b=>{const active=b.dataset.guide===mode;b.setAttribute('aria-expanded',String(active));b.nextElementSibling.inert=!active;});
  pressed('[data-mode]',mode,'mode');$('order').hidden=mode!=='dual';$('order').textContent=reverse?t('English first ↑','英文在上 ↑'):t('Chinese first ↑','中文在上 ↑');
  $('inline-title').textContent=mode==='zh'||(mode==='dual'&&reverse)?'斑马鱼细胞间的通讯':'How zebrafish cells communicate';
  $('inline-title').lang=mode==='zh'||(mode==='dual'&&reverse)?'zh':'en';
  const langs=mode==='dual'?(reverse?['zh','en']:['en','zh']):[mode];
  $('passages').replaceChildren(...lines.map((pair,i)=>{const p=node('p',undefined,'pair-line');langs.forEach(lang=>p.append(languageLine(pair,lang,i,true)));return p;}));
  $('definition').hidden=term===null;if(term!==null)selectTerm(term);fade($('passages'));
}
all('[data-mode]').forEach(b=>b.onclick=()=>{mode=b.dataset.mode;term=null;drawInline();});
$('order').onclick=()=>{reverse=!reverse;drawInline();};
const panels=[$('left-pane'),$('right-pane')];
const paneSections=[
 ['Cellular communication','细胞通讯',lines[0][0],lines[0][1]],
 ['Identifying candidate ligands','识别候选配体','The authors combined predicted protein locations with existing annotations to identify possible ligands and membrane receptors.','研究者将预测的蛋白定位与已有注释结合，识别潜在的配体和膜受体。'],
 ['Fig. 1 · Cellular localization','图 1 · 细胞定位','Panels B and B′ distinguish protein counts from the number of genes encoding those proteins.','B 和 B′ 分别统计蛋白数量与编码这些蛋白的基因数量。']
];
let linked=true,side=1,activePane=0,pairTerm=null;
function showMatch(i){
 pairTerm=i;all('[data-match]').forEach(b=>b.setAttribute('aria-pressed',String(+b.dataset.match===i)));
 $('aligned').hidden=false;$('aligned').textContent=terms[i][0]+'　↔　'+terms[i][1];fade($('aligned'));
}
function splitLine(pair,k,i){
 const p=node('p'),str=pair[k],term=terms[i][k],at=str.indexOf(term);
 if(at<0){p.textContent=str;return p;}
 const b=node('button',term,'term');b.dataset.match=i;b.onclick=()=>showMatch(i);p.append(str.slice(0,at),b,str.slice(at+term.length));return p;
}
panels.forEach((pane,k)=>{
 pane.lang=k?'zh':'en';
 paneSections.forEach((item,i)=>{
   const sec=node('section'), title=node('h3',item[k]);sec.append(node('span',i===2?'Fig. 1':'DanioTalk','paper-ref'),title);
   if(i===2){const f=node('figure'),img=node('img');img.src='assets/daniotalk-figure1.webp';img.alt=k?'图 1 · 斑马鱼蛋白的细胞定位':'Figure 1 · Zebrafish protein localization';img.loading='lazy';f.append(img,node('figcaption',item[k+2]));sec.append(f);}
   else if(i===0){sec.append(splitLine(lines[0],k,0),splitLine(lines[2],k,2));}else{sec.append(node('p',item[k+2]),splitLine(lines[1],k,1));}pane.append(sec);
 });
 for(const ev of ['pointerdown','wheel','touchstart','keydown','focus'])pane.addEventListener(ev,()=>{activePane=k;},{passive:true});
 pane.addEventListener('scroll',()=>{if(linked&&activePane===k)mirror(k);},{passive:true});
});
function mirror(k){const a=panels[k],b=panels[1-k],span=a.scrollHeight-a.clientHeight;const y=span?a.scrollTop/span*(b.scrollHeight-b.clientHeight):0;if(Math.abs(b.scrollTop-y)>1)b.scrollTop=y;}
function sync(on){linked=on;pressed('[data-sync]',on?'on':'off','sync');if(on)mirror(activePane);}
function jumpPane(k,i){const p=panels[k];activePane=k;p.scrollTop=p.children[i].offsetTop;const target=p.children[i];target.classList.remove('spot-source');void target.offsetWidth;target.classList.add('spot-source');}
all('[data-sync]').forEach(b=>b.onclick=()=>sync(b.dataset.sync==='on'));
const indexMenu=$('index-menu');
function setIndex(open){indexMenu.hidden=!open;$('figure-index').setAttribute('aria-expanded',String(open));}
$('figure-index').onclick=()=>setIndex(indexMenu.hidden);
all('[data-side]').forEach(b=>b.onclick=()=>{side=+b.dataset.side;pressed('[data-side]',side,'side');});
$('go-caption').onclick=()=>{sync(false);jumpPane(side,2);setIndex(false);};
const statements=[
 ['Protein location helped the authors identify potential ligands and membrane receptors.','研究者借助蛋白定位识别潜在的配体和膜受体。'],
 ['The atlas combines zebrafish interaction records with pairs inferred from human data.','图谱整合了斑马鱼已有的相互作用记录，以及根据人类数据推断的配对。'],
 ['A candidate interaction still needs evidence in the cell types being studied.','一个候选配对是否在所研究的细胞类型中起作用，还需要相应证据。']
];
const answers=[
 ['Location narrows the list of proteins that could signal outside a cell or receive a signal at its surface.','定位信息能帮助缩小候选范围，找出可能在细胞外传递信号或在细胞表面接收信号的蛋白。'],
 ['The atlas draws on two kinds of evidence. Check the source of a pair to see whether it comes from a zebrafish interaction record or a human counterpart.','图谱使用了两类证据。核对配对的来源，就能区分斑马鱼相互作用记录和来自人类同源配对的推断。'],
 ['A listed pair is a candidate. Evidence from the cells of interest is needed to establish that signaling occurs there.','列出的配对是一个候选；确认它在特定细胞中传递信号，需要来自这些细胞的证据。']
];
const storageKey='ask-showcase-daniotalk-notes-v1';
function emptyEntry(){return {highlight:false,comment:'',note:null};}
function restore(){let data;try{data=JSON.parse(read(storageKey));}catch{}return statements.map((_,i)=>{
 const item=data?.[i]||{};return {highlight:item.highlight===true,comment:typeof item.comment==='string'?item.comment:'',note:typeof item.note==='string'?item.note:null};
});}
const personal=restore();let preview=null;
let selected=0,tab='margin',editing=null,source=null;
function entries(){return preview||personal;}
function commit(){if(!preview&&!save(storageKey,JSON.stringify(personal)))notify(t('Available for this visit.','本次浏览期间可用。'));}
const status=node('span','','sr');status.setAttribute('role','status');$('annotations').after(status);function notify(msg){status.textContent=msg;}
function setEditor(kind){editing=kind;$('editor').hidden=kind===null;if(!editing)return;
 const e=entries()[selected];$('editor').querySelector('label').textContent=kind==='note'?t('Notebook entry','笔记正文'):t('Your comment','你的批注');
 $('editor').querySelector('[type=submit]').textContent=kind==='note'?t('Save note','保存笔记'):t('Save comment','保存批注');
 $('comment-input').value=kind==='note'?(e.note??''):e.comment;}
function drawPaper(){
 $('selectable').replaceChildren(...statements.map((pair,i)=>{const b=node('button',undefined,'mark-line');b.append(node('span',t(...pair)));b.dataset.line=i;
 b.setAttribute('aria-pressed',String(selected===i));b.classList.toggle('marked',entries()[i].highlight);
 b.onclick=()=>{selected=i;source=null;setEditor(null);drawMarks();$('selectable').querySelector('[data-line="'+i+'"]').focus({preventScroll:true});};return b;}));
}
function drawMargin(){
 pressed('[data-tab]',tab,'tab');const list=$('annotations');list.replaceChildren();let count=0;
 entries().forEach((e,i)=>{if(tab==='notes'?e.note===null:!e.highlight&&!e.comment)return;count++;
 const card=node('div',undefined,'note-card'), quote=node('button','“'+t(...statements[i])+'”');
 quote.onclick=()=>{selected=i;source=null;setEditor(null);drawMarks();flashSource(i);};card.append(quote);
 const text=tab==='notes'?e.note:e.comment;if(text)card.append(node('p',text));
 if(tab==='notes'){const edit=node('button',t('Edit note','编辑笔记'),'plain');edit.onclick=()=>{selected=i;drawPaper();setEditor('note');$('comment-input').focus();};card.append(edit);}
 list.append(card);
 });
 if(!count)list.append(node('p',tab==='notes'?t('Add an excerpt to start a note.','将选中的摘录加入笔记。'):t('Select a sentence to highlight or comment.','选一句话，即可高亮或批注。')));
 $('ask-result').hidden=source===null;if(source!==null)$('ask-text').textContent=t(...answers[source]);
}
function drawMarks(){drawPaper();drawMargin();document.querySelector('[data-action=highlight]').setAttribute('aria-pressed',String(entries()[selected].highlight));}
function flashSource(i){const b=document.querySelector('[data-line="'+i+'"]');b.focus({preventScroll:true});b.scrollIntoView({block:'nearest',behavior:reduce.matches?'instant':'smooth'});b.classList.remove('spot-source');void b.offsetWidth;b.classList.add('spot-source');}
function markAction(action,byTour=false){
 const e=entries()[selected];setEditor(null);source=null;
 if(action==='highlight'){e.highlight=byTour||!e.highlight;tab='margin';commit();}
 if(action==='comment'){tab='margin';setEditor('comment');}
 if(action==='note'){tab='notes';if(e.note===null)e.note=e.comment;commit();}
 if(action==='ask'){tab='margin';source=selected;}
 drawMarks();if(action==='comment'&&!byTour)$('comment-input').focus();
}
all('[data-action]').forEach(b=>b.onclick=()=>markAction(b.dataset.action));
all('[data-tab]').forEach(b=>b.onclick=()=>{tab=b.dataset.tab;source=null;setEditor(null);drawMarks();});
$('editor').onsubmit=e=>{e.preventDefault();const v=$('comment-input').value.trim();if(editing==='note')entries()[selected].note=v;else entries()[selected].comment=v;
 commit();setEditor(null);drawMarks();if(!preview)document.querySelector('[data-tab="'+tab+'"]').focus({preventScroll:true});};
$('cancel-edit').onclick=()=>setEditor(null);
$('return-source').onclick=()=>{if(source===null)return;selected=source;drawMarks();flashSource(source);};
let lens='en',evidence=false;
const lensTitle=['Where proteins are found','蛋白位于何处'];
const lensText=['The authors used cell-location predictions to expand the list of possible signaling proteins. Figure 1 separates the number of proteins from the number of genes that encode them.','研究者用细胞定位预测扩大了候选信号蛋白的范围。图 1 分别统计蛋白及其编码基因的数量。'];
function bilingual(target,pair){const langs=lens==='both'?[0,1]:[lens==='zh'?1:0];target.replaceChildren(...langs.map(k=>{const el=node(target.tagName==='H3'?'span':'p',pair[k]);el.lang=k?'zh':'en';el.style.display='block';return el;}));}
function drawLens(){pressed('[data-lens]',lens,'lens');bilingual($('lens-heading'),lensTitle);bilingual($('lens-copy'),lensText);$('evidence').hidden=!evidence;
 $('show-evidence').setAttribute('aria-expanded',String(evidence));$('show-evidence').textContent=evidence?t('Hide source −','收起出处 −'):t('Read source passage +','查看原句 +');
 bilingual($('evidence'),['“This corresponds to 2,571 (10%) and 4,002 (15%) genes that code extracellular- and membrane-localized proteins, respectively (Figure 1B′).”','“这分别对应编码细胞外和膜定位蛋白的 2,571 个（10%）和 4,002 个（15%）基因（图 1B′）。”']);
 $('evidence').append(node('small',t('Chodkowski et al. · PDF p. 3 · Results','Chodkowski 等 · PDF 第 3 页 · 结果')));}
all('[data-lens]').forEach(b=>b.onclick=()=>{lens=b.dataset.lens;drawLens();fade($('lens-copy'));});
$('show-evidence').onclick=()=>{evidence=!evidence;drawLens();if(evidence)fade($('evidence'));};
$('zoom').onclick=()=>$('figure-dialog').showModal();$('figure-dialog').onclick=e=>{if(e.target===$('figure-dialog'))$('figure-dialog').close();};
let web=false;
function drawWeb(){const b=$('web-toggle');b.setAttribute('aria-pressed',String(web));b.textContent=web?t('Show original','恢复原文'):t('Translate page','翻译网页');$('web-copy').replaceChildren(...[lines[0],lines[2]].flatMap(pair=>(web?[0,1]:[0]).map(k=>{const p=node('p',pair[k]);p.lang=k?'zh':'en';return p;})));}
$('web-toggle').onclick=()=>{web=!web;drawWeb();fade($('web-copy'));};
const writing=new Map();
function finishWriting(scene){writing.get(scene)?.();}
function typeText(scene,text,write){
 finishWriting(scene);
 if(reduce.matches){write(text);return;}
 let end=0;write('');
 const timer=setInterval(()=>{end+=Math.max(1,Math.ceil(text.length/44));write(text.slice(0,end));if(end>=text.length)finishWriting(scene);},25);
 writing.set(scene,()=>{clearInterval(timer);writing.delete(scene);write(text);});
}
// The paper shown in the reader, its citations and its thread use the same page records.
const readingPapers = {
 danio: {
  file:'DanioTalk', journal:'iScience · 2023', doi:'10.1016/j.isci.2023.107309',
  title:'A ligand-receptor interactome atlas of the zebrafish',
  pages:[
   {number:3, lines:[
    "DeepLoc 2.0 predicted that 3,699 (8%) and 6,481 (14%) of proteins were exclusively extracellular- and cell membrane-localized, respectively (Figure 1B and Table S1).",
    "This corresponds to 2,571 (10%) and 4,002 (15%) genes that code extracellular- and membrane-localized proteins, respectively (Figure 1B′)."
   ], questions:[
    ['How many proteins were predicted to be extracellular?','预测仅位于细胞外的蛋白有多少个？'],
    ['And how many genes encode those proteins?','那编码这些细胞外蛋白的基因有多少个？']
   ], answers:[
    ['DeepLoc predicted 3,699 exclusively extracellular proteins, or 8% of the proteins analyzed.','DeepLoc 预测有 3,699 个蛋白仅位于细胞外，占所分析蛋白的 8%。'],
    ['Those 3,699 extracellular proteins correspond to 2,571 genes. Figure 1 counts proteins and their encoding genes separately.','这 3,699 个细胞外蛋白对应 2,571 个编码基因。图 1 分别统计了蛋白和编码基因。']
   ]},
   {number:4, lines:[
    "We identified that out of the 2,788 DanioTalk ligand-coding genes, 10.6%, i.e., 296 ligands are likely to be membrane-bound ligands (Figure S2E)."
   ], questions:[['What does this page report?','这一页的结果是什么？'],['What fraction is that?','这个比例是多少？']], answers:[
    ['The authors identified 296 likely membrane-bound ligands in a set of 2,788 ligand-coding genes.','作者从 2,788 个配体编码基因中识别出 296 个可能与膜结合的配体。'],
    ['The paper gives 10.6% for the likely membrane-bound group.','论文报告，可能与膜结合的这一组占 10.6%。']
   ]}
  ]
 },
 pan: {
  file:'Human pangenome', journal:'Nature · 2023', doi:'10.1038/s41586-023-05896-x',
  title:'A draft human pangenome reference',
  pages:[{number:11, lines:['We have publicly released 94 de novo haplotype assemblies from a diverse group of 47 individuals.'],
   questions:[['How many people contributed to this reference?','这份参考基因组包含多少名参与者？'],['How many haplotype assemblies did they release?','他们一共发布了多少份单倍型组装？']],
   answers:[['The team released assemblies from 47 individuals.','研究团队发布了来自 47 名参与者的组装结果。'],['They released 94 haplotype assemblies from those 47 participants.','这 47 名参与者对应 94 份已发布的单倍型组装。']]}]
 }
};
const requests = {
 mark:['Highlight the sentence that supports that answer.','把支持刚才回答的原句标黄。'],
 note:['Save that answer as a note under this paper.','把刚才的回答存成这篇论文的笔记。']
};
const promptLabels = {
 ask:['Ask about this page','问当前页'], follow:['Follow up','接着问'], mark:['Highlight evidence','标黄证据'], note:['Save a note','记笔记']
};
function newReadingSession(){
 const papers={};
 for(const id of Object.keys(readingPapers))papers[id]={page:0,history:[],draft:'',highlights:new Set(),notes:[]};
 return {file:'danio',papers};
}
let reading=newReadingSession(), savedReading=null, handsOn=false, locateTimer;
const activePaper=()=>readingPapers[reading.file];
const thread=()=>reading.papers[reading.file];
const activePage=()=>activePaper().pages[thread().page];
const display=text=>Array.isArray(text)?t(...text):text;
const refKey=ref=>ref.page+'-'+ref.line;
const pageLabel=n=>t('PDF p. '+n,'PDF 第 '+n+' 页');
function requestFor(kind){
 if(kind==='ask')return activePage().questions[0];
 if(kind==='follow'){const ref=lastAnswer()?.ref;return (ref?activePaper().pages[ref.page]:activePage()).questions[1];}
 return requests[kind];
}
function drawSource(){
 const paper=activePaper(), state=thread(), page=activePage();
 clearTimeout(locateTimer);
 all('[data-file]').forEach(b=>{
  const active=b.dataset.file===reading.file;
  b.setAttribute('aria-selected',String(active));b.tabIndex=active?0:-1;
 });
 $('paper-workspace').setAttribute('aria-labelledby','file-'+reading.file);
 $('ask-paper-title').textContent=paper.title;
 const link=$('ask-publication');link.textContent=paper.journal+' ↗';link.href='https://doi.org/'+paper.doi;
 $('ask-page').textContent=pageLabel(page.number);
 $('ask-prev').disabled=state.page===0;$('ask-next').disabled=state.page===paper.pages.length-1;
 $('ask-prev').hidden=$('ask-next').hidden=paper.pages.length===1;
 $('ask-context').textContent=t('Reading ','正在读取 ')+paper.file+' · '+pageLabel(page.number);
 $('ask-passages').replaceChildren(...page.lines.map((sentence,line)=>{
  const p=node('p'),mark=state.highlights.has(refKey({page:state.page,line}));
  p.dataset.passage=line;p.tabIndex=-1;p.append(node(mark?'mark':'span',sentence));return p;
 }));
 $('ask-notes').hidden=!state.notes.length;
 $('ask-notes').querySelector('ul').replaceChildren(...state.notes.map(note=>node('li',display(note))));
}
function locate(ref,interactive=false){
 if(ref.file!==reading.file)return;
 thread().page=ref.page;drawSource();
 const p=$('ask-passages').children[ref.line];
 if(!p)return;
 p.classList.add('located');
 if(interactive){p.focus({preventScroll:true});p.scrollIntoView({block:'nearest',behavior:reduce.matches?'instant':'smooth'});}
 locateTimer=setTimeout(()=>p.classList.remove('located'),3000);
}
function drawChat(){
 const log=$('conversation'),state=thread();drawSource();
 log.replaceChildren(...state.history.map(msg=>{
  const row=node('div',undefined,'chat-message '+msg.role);
  row.append(node('strong',msg.role==='user'?t('You','你'):'Ask GPT'),node('p',display(msg.text)));
  if(msg.ref){
   const ref=msg.ref, n=readingPapers[ref.file].pages[ref.page].number;
   const b=node('button',t('View source · p. '+n,'查看原句 · 第 '+n+' 页')+' ↗','chat-citation');
   b.type='button';b.dataset.cite=refKey(ref);b.onclick=()=>locate(ref,true);row.append(b);
  }return row;
 }));
 if(!state.history.length)log.append(node('p',t('What would you like to know about this page?','这页论文，你想问什么？'),'chat-placeholder'));
 log.scrollTop=log.scrollHeight;
 $('ask-input').value=state.draft;$('ask-input').placeholder=t('Ask about this paper…','就这篇论文提问…');
 all('[data-prompt]').forEach(b=>{b.textContent=display(promptLabels[b.dataset.prompt]);b.title=display(requestFor(b.dataset.prompt));});
 $('my-chat').hidden=!savedReading;
}
function openPaper(id){
 finishWriting('chat');reading.file=id;drawChat();
}
function turnExcerpt(amount){
 const i=thread().page+amount;
 if(!activePaper().pages[i])return;
 finishWriting('chat');thread().page=i;drawChat();fade($('ask-passages'));
}
all('[data-file]').forEach(b=>{
 b.onclick=()=>openPaper(b.dataset.file);
 b.onkeydown=e=>{
  if(!['ArrowLeft','ArrowRight','Home','End'].includes(e.key))return;
  e.preventDefault();const files=all('[data-file]');
  const next=e.key==='Home'?files[0]:e.key==='End'?files.at(-1):files.find(f=>f!==b);
  openPaper(next.dataset.file);next.focus();
 };
});
$('ask-prev').onclick=()=>turnExcerpt(-1);$('ask-next').onclick=()=>turnExcerpt(1);
function lastAnswer(){
 const msg=thread().history.findLast(m=>m.role==='assistant'&&!m.receipt);
 return msg?.answer?msg:null;
}
function pageAnswer(pageIndex,follow=false){
 const page=activePaper().pages[pageIndex];
 return {answer:true,text:page.answers[follow?1:0],ref:{file:reading.file,page:pageIndex,line:follow?page.lines.length-1:0}};
}
function evidenceForCommand(text,prior){
 const paper=activePaper();
 for(const [pageIndex,page] of paper.pages.entries()){
  const line=page.lines.findIndex(s=>text.toLowerCase().includes(s.toLowerCase().replace(/\.$/,'')));
  if(line!==-1)return {file:reading.file,page:pageIndex,line};
 }
 if(reading.file==='danio'){
  if(/membrane.bound ligand|膜结合.*配体|296|2,?788/i.test(text))return {file:'danio',page:1,line:0};
  if(/encoding gene|genes? (that )?encode|基因数|编码基因|2,?571|4,?002/i.test(text))return {file:'danio',page:0,line:1};
  if(/extracellular protein|protein count|细胞外蛋白|蛋白数|3,?699|6,?481/i.test(text))return {file:'danio',page:0,line:0};
 }else if(/haplotype|participant|individual|单倍型|参与者|样本量|47|94/i.test(text))return {file:'pan',page:0,line:0};
 if(/that answer|cited|citation|evidence|this sentence|that sentence|刚才|引用|证据|这句|结论|重点/i.test(text))return prior?.ref;
 return undefined;
}
function replyTo(text){
 const state=thread(),prior=lastAnswer();
 const highlight=/\bhighlight\b|标黄|高亮|标出来/i.test(text);
 const note=/\bnotes?\b|记下|笔记/i.test(text);
 if(highlight||note){
  const ref=evidenceForCommand(text,prior);
  const custom=note&&text.match(/(?:note|笔记|记下)[：:]\s*(.+)$/i)?.[1]?.trim();
  if((highlight&&!ref)||(note&&!custom&&!prior))return {text:['Ask about the page first, or name the passage to highlight.','可以先问当前页的内容，或说出要高亮的原句。']};
  if(highlight){state.highlights.add(refKey(ref));state.page=ref.page;}
  if(note){const body=custom||prior.text;if(!state.notes.includes(body))state.notes.push(body);}
  const receipt=highlight&&note?['Highlighted the passage and saved a paper note.','已标黄原句，并把笔记存到本篇论文。']:highlight?['Highlighted the source sentence.','已在原文中标黄这句话。']:['Saved to this paper’s notes.','已存入本篇论文的笔记。'];
  return {receipt:true,text:receipt,ref:highlight?ref:prior?.ref};
 }
 if(/what is a ligand|什么是配体/i.test(text))return {text:['A ligand is a molecule that binds to a target such as a receptor.','配体是能与受体等靶点结合的分子。']};
 if(/give me an example|举个例子/i.test(text))return {text:['Insulin is one example. It binds to the insulin receptor.','胰岛素就是一个例子，它能与胰岛素受体结合。']};
 if(reading.file==='danio'){
  if(/genes encode|编码.*基因|基因.*多少|gene count/i.test(text))return pageAnswer(0,true);
  if(/extracellular|细胞外|3,?699/i.test(text))return pageAnswer(0);
  if(/fraction|比例|百分比/i.test(text))return pageAnswer(1,true);
  if(/membrane.bound|膜结合/i.test(text))return pageAnswer(1);
 }else{
  if(/haplotype|单倍型/i.test(text))return pageAnswer(0,true);
  if(/people|individual|participant|参与者|多少人/i.test(text))return pageAnswer(0);
 }
 if(/follow.up|接着问|然后呢|tell me more/i.test(text)&&prior)return pageAnswer(prior.ref.page,true);
 if(/this page|summari[sz]e|这[一]?页|当前页|总结|概括/i.test(text))return pageAnswer(state.page);
 return {text:['Try “Ask about this page”, then ask me to highlight its evidence or save the answer as a note.','试试「问当前页」，接着让我标黄证据，或把回答存成笔记。']};
}
function sendChat(question){
 const text=display(question).trim();if(!text)return;
 finishWriting('chat');
 const msg=replyTo(text), state=thread();
 state.history.push({role:'user',text:question},{role:'assistant',...msg});state.draft='';drawChat();
 const log=$('conversation'),p=log.lastElementChild.querySelector('p');
 typeText('chat',display(msg.text),value=>{p.textContent=value;log.scrollTop=log.scrollHeight;});
 if(handsOn)$('ask-announcement').textContent=display(msg.text);
}
$('ask-input').oninput=()=>{thread().draft=$('ask-input').value;};
$('ask-form').onsubmit=e=>{e.preventDefault();sendChat($('ask-input').value);};
$('new-chat').onclick=()=>{finishWriting('chat');thread().history=[];thread().draft='';drawChat();$('ask-input').focus({preventScroll:true});};
all('[data-prompt]').forEach(b=>b.onclick=()=>sendChat(requestFor(b.dataset.prompt)));
function beginPaperTour(){
 if(handsOn&&!savedReading)savedReading=reading;
 handsOn=false;reading=newReadingSession();drawChat();
}
function takeOverPaper(){
 if(handsOn)return;
 handsOn=true;thread().draft=$('ask-input').value;
}

const film=$('recording'),filmBox=$('film');let pendingChapter=null,filmVisible=false,viewerPaused=false;
function maybePlayFilm(){
 if(!filmVisible||document.hidden||!filmBox.open){film.pause();return;}
 if(!reduce.matches&&!viewerPaused)film.play().catch(()=>{});
}
function seekRecording(){
 if(pendingChapter===null||!film.readyState||!filmBox.open)return;
 film.currentTime=pendingChapter;pendingChapter=null;viewerPaused=false;film.play().catch(()=>{});
}
all('[data-at]').forEach(b=>b.onclick=()=>{pendingChapter=+b.dataset.at;if(film.readyState)seekRecording();else film.load();});
film.addEventListener('loadedmetadata',seekRecording);
film.addEventListener('timeupdate',()=>{const btns=all('[data-at]');btns.forEach((b,i)=>b.setAttribute('aria-pressed',String(+b.dataset.at<=film.currentTime+.03&&(!btns[i+1]||+btns[i+1].dataset.at>film.currentTime+.03))));});
film.addEventListener('pause',()=>{if(filmVisible&&filmBox.open&&!document.hidden&&!film.ended)viewerPaused=true;});
film.addEventListener('play',()=>{viewerPaused=false;});
new IntersectionObserver(([e])=>{filmVisible=e.isIntersecting&&e.intersectionRatio>=.12;maybePlayFilm();},{threshold:[0,.12]}).observe(film);
filmBox.addEventListener('toggle',()=>{if(!filmBox.open)pendingChapter=null;maybePlayFilm();});
document.addEventListener('visibilitychange',maybePlayFilm);
reduce.addEventListener('change',()=>{if(reduce.matches)film.pause();else maybePlayFilm();});
// The tour calls the same controls as a visitor. Each scene yields on real input.
const step=(selector,en,zh,run)=>({selector,en,zh,run});
const plans={
 inline:[
 step('[data-mode=en]','Read the original','阅读原文',()=>{mode='en';reverse=false;term=null;drawInline();}),
 step('[data-term="1"]','Look up “ligand”','点选 ligand 查词',()=>selectTerm(1)),
 step('[data-mode=zh]','Read the translation','阅读整页译文'),
 step('[data-mode=dual]','Compare each passage','逐段对照'),
 step('#order','Swap the reading order','交换上下顺序')],
 split:[
 step('[data-sync=on]','Read both panes together','联动阅读',()=>{activePane=0;panels[0].scrollTop=0;sync(true);setIndex(false);$('aligned').hidden=true;all('[data-match]').forEach(b=>b.setAttribute('aria-pressed','false'));}),
 step('[data-match="0"]','Match a phrase in both panes','看两栏中的对应词组',()=>showMatch(0)),
 step('#left-pane','Follow the methods','两栏一起翻到方法',()=>jumpPane(0,1)),
 step('#figure-index','Find a figure','打开图表索引',()=>setIndex(true)),
 step('[data-side="1"]','Choose the right pane','选择右栏'),
 step('#go-caption','Jump to the caption','仅右栏定位图注')],
 chat:[
 step('#ask-input','Ask about the open page','直接问正在读的这一页',()=>{beginPaperTour();typeText('chat',display(requestFor('ask')),v=>{$('ask-input').value=v;});}),
 step('#send-chat','Read the answer with its source','回答附上原文出处',()=>sendChat(requestFor('ask'))),
 step('#file-pan','Open a different paper','换一篇论文，打开独立对话',()=>openPaper('pan')),
 step('[data-prompt=ask]','Ask about the second paper','就第二篇论文提问',()=>sendChat(requestFor('ask'))),
 step('#file-danio','Return to your first conversation','切回第一篇，接上之前的对话',()=>openPaper('danio')),
 step('[data-prompt=follow]','Follow up on the earlier result','沿着刚才的结果追问',()=>sendChat(requestFor('follow'))),
 step('#ask-next','Read on to the next page','继续翻到下一页',()=>turnExcerpt(1)),
 step('.chat-message:last-child .chat-citation','Follow the citation back to its sentence','点回答里的出处，跳回原句',()=>locate(lastAnswer().ref)),
 step('[data-prompt=mark]','Ask GPT to highlight that evidence','告诉助手，把这句证据标黄',()=>sendChat(requestFor('mark'))),
 step('[data-prompt=note]','Save the answer under this paper','让助手把回答存成本篇笔记',()=>sendChat(requestFor('note')))],
 mark:[
 step('[data-line="1"]','Select a passage','选中一段原文',()=>{preview=statements.map(emptyEntry);selected=1;tab='margin';source=null;setEditor(null);drawMarks();}),
 step('[data-action=highlight]','Highlight the sentence','一键高亮',()=>markAction('highlight',true)),
 step('[data-action=comment]','Attach a comment','在原句旁批注',()=>{markAction('comment',true);}),
 step('#comment-input','Write a comment','写下批注',()=>{markAction('comment',true);typeText('mark',t('Check the evidence for each pair.','逐对核对证据来源。'),v=>{$('comment-input').value=v;});}),
 step('#editor [type=submit]','Save the comment','保存批注',()=>{if(!editing)markAction('comment',true);$('comment-input').value=t('Check the evidence for each pair.','逐对核对证据来源。');$('editor').requestSubmit();}),
 step('[data-action=note]','Collect it in a note','将摘录与批注加入笔记',()=>markAction('note',true)),
 step('[data-action=ask]','Ask about the passage','就选段提问',()=>markAction('ask',true)),
 step('#return-source','Find the source sentence','回到原句',()=>{selected=source??1;drawMarks();const el=document.querySelector('[data-line="'+selected+'"]');el.classList.add('spot-source');})],
 lens:[
 step('[data-lens=en]','Read the English guide','阅读英文导读',()=>{lens='en';evidence=false;document.querySelector('.lens-window').classList.remove('figure-detail');drawLens();}),
 step('[data-lens=both]','Compare both languages','切换中英对照'),
 step('#show-evidence','Check the source and page','查看原句与页码',()=>{evidence=true;drawLens();}),
 step('#zoom','Inspect the original figure','放大查看原图',()=>document.querySelector('.lens-window').classList.add('figure-detail'))],
 web:[
 step('#web-toggle','Read the web page','查看网页原文',()=>{web=false;drawWeb();}),
 step('#web-toggle','Translate the paragraphs','在段落下显示译文'),
 step('#web-toggle','Restore the original','恢复网页原文')]
};
const tours=[];
function makeTour(root){
 const name=root.dataset.scene,steps=plans[name],toggle=root.querySelector('.tour-toggle'),caption=root.querySelector('.tour-step'),tracks=root.querySelector('.tracks');
 const cursor=node('div',undefined,'demo-pointer');cursor.setAttribute('aria-hidden','true');cursor.innerHTML='<svg viewBox="0 0 25 30"><path d="M2 2 22 16 13.4 17 9 26Z"/></svg>';root.append(cursor);
 let pos=-1,explicitPause=false,takenOver=false,visible=false,timer,activeTarget=null;
 const running=()=>!explicitPause&&!takenOver;
 const dots=steps.map((step,i)=>{
  const b=node('button');b.onclick=()=>{stop();for(let j=0;j<=i;j++){finishWriting(name);apply(j);}pos=i;render();};tracks.append(b);return b;
 });
 function render(){
  toggle.innerHTML=controlIcon(running());toggle.append(running()?t('Pause','暂停'):t('Play','播放'));
  const label=steps[Math.max(pos,0)];caption.textContent=t(label.en,label.zh);
  dots.forEach((b,i)=>{b.setAttribute('aria-current',String(i===pos));b.setAttribute('aria-label',t(steps[i].en,steps[i].zh));});
 }
 function clear(){
  clearTimeout(timer);activeTarget?.classList.remove('acted');activeTarget=null;cursor.classList.remove('show');finishWriting(name);
 }
 function stop(){takenOver=true;clear();render();}
 function apply(i){const s=steps[i];if(s.run)s.run();else root.querySelector(s.selector)?.click();}
 function position(el){
  if(!el||el.closest('[hidden]')||reduce.matches)return;
  const a=root.getBoundingClientRect(),b=el.getBoundingClientRect();
  cursor.style.transform='translate('+Math.round(b.x-a.x+b.width*.58)+'px,'+Math.round(b.y-a.y+Math.min(b.height*.55,22))+'px)';cursor.classList.add('show');
 }
 function run(delay=120){
  clear();if(!visible||document.hidden||!running())return;
  timer=setTimeout(()=>{
   const next=(pos+1)%steps.length;position(root.querySelector(steps[next].selector));
   timer=setTimeout(()=>{
    pos=next;apply(pos);render();
    const actual=root.querySelector(steps[pos].selector);
    if(actual&&!actual.closest('[hidden]')){actual.classList.add('acted');activeTarget=actual;}
    timer=setTimeout(()=>run(100),pos===steps.length-1?2650:1950);
   },reduce.matches?0:360);
  },delay);
 }
 function manual(e){
  if(!e.isTrusted||e.target.closest('.tourbar'))return;
  stop();
  if(name==='chat')takeOverPaper();
  if(name==='mark'&&preview){
   preview=null;queueMicrotask(()=>{if(!preview){drawMargin();all('[data-line]').forEach((b,i)=>b.classList.toggle('marked',personal[i].highlight));}});
  }
 }
 root.addEventListener('pointerdown',e=>{if(e.pointerType!=='touch'&&!e.target.closest('.note-card'))manual(e);},true);
 root.addEventListener('click',manual,true);root.addEventListener('keydown',manual,true);
 root.addEventListener('focusin',e=>{if(e.target.matches('input,textarea')&&!e.target.closest('.tourbar'))manual(e);});
 for(const event of ['wheel','touchmove'])root.addEventListener(event,e=>{if(e.target.closest('.scroll-paper,#conversation,#ask-notes'))manual(e);},{passive:true});
 toggle.onclick=()=>{
  if(running()){explicitPause=true;clear();}
  else{if(takenOver)pos=-1;takenOver=false;explicitPause=false;run();}
  render();
 };
 if(name==='chat')$('my-chat').onclick=()=>{
  if(!savedReading)return;
  stop();reading=savedReading;savedReading=null;handsOn=true;drawChat();
 };
 function restart(){if(running()){if(name!=='chat')pos=-1;run();}render();}
 const obs=new IntersectionObserver(([entry])=>{
  const next=entry.isIntersecting&&entry.intersectionRatio>=.12;
  if(visible===next)return;
  visible=next;
  if(visible){
   const draft=(name==='mark'&&editing&&!preview)||(name==='chat'&&handsOn);
   if(!draft&&!explicitPause){takenOver=false;pos=-1;}
   run();render();
  }else clear();
 },{threshold:[0,.12],rootMargin:'-5% 0px -6%'});
 obs.observe(root);document.addEventListener('visibilitychange',()=>run());reduce.addEventListener('change',()=>run());
 render();return {render,stop,restart};
}
function applyLocale(first=false){
 document.documentElement.lang=locale==='zh'?'zh-CN':'en';document.title=t('Ask for GPT — A reading companion for Zotero and Chrome','Ask for GPT — Zotero 和 Chrome 阅读助手');
 original.forEach((en,el)=>el.textContent=t(en,el.dataset.zh));aria.forEach((en,el)=>el.setAttribute('aria-label',t(en,el.dataset.ariaZh)));
 $('locale').textContent=t('中文','English');$('locale').lang=t('zh-CN','en');$('locale').setAttribute('aria-label',t('切换到中文','Switch to English'));
 document.querySelector('meta[name=description]').content=t('A reading companion for bilingual papers, source passages and notes in Zotero and Chrome.','在 Zotero 和 Chrome 里对照读论文、回查原句与记录笔记。');
 document.querySelector('.sample-link').href='paper-sample.html?lang='+locale;
 $('install').href=locale==='zh'?'https://github.com/Woyekun-cell/Ask-for-GPT/blob/main/docs/INSTALL.macOS.zh-CN.md':'https://github.com/Woyekun-cell/Ask-for-GPT/blob/main/README.en.md#download-and-install';
 finishWriting('chat');finishWriting('mark');
 // Preserve text already typed when the interface language changes.
 const draft=$('comment-input').value;drawInline();drawMarks();if(editing){setEditor(editing);$('comment-input').value=draft;}
 if(first||lens!=='both')lens=locale;drawLens();drawWeb();
 drawChat();tours.forEach(x=>x.restart());window.dispatchEvent(new CustomEvent('showcase-locale',{detail:locale}));
}
$('locale').onclick=()=>{locale=locale==='en'?'zh':'en';save('ask-showcase-language',locale);applyLocale();};
sync(true);pressed('[data-side]',side,'side');applyLocale(true);
all('[data-scene]').forEach(el=>tours.push(makeTour(el)));
all('[data-guide]').forEach(b=>b.onclick=()=>{tours[0].stop();mode=b.dataset.guide;term=null;drawInline();});
all('.segments').forEach(group=>{
 function indicate(){
  const b=group.querySelector('[aria-pressed=true]');if(!b||!b.offsetWidth)return;
  group.style.setProperty('--choice-x',b.offsetLeft+'px');group.style.setProperty('--choice-y',b.offsetTop+'px');
  group.style.setProperty('--choice-w',b.offsetWidth+'px');group.style.setProperty('--choice-h',b.offsetHeight+'px');group.classList.add('tracked');
 }
 new MutationObserver(indicate).observe(group,{subtree:true,attributes:true,attributeFilter:['aria-pressed']});
 new ResizeObserver(indicate).observe(group);document.fonts.ready.then(indicate);indicate();
});
const menu=document.querySelector('.chapter-menu');
menu.querySelectorAll('a').forEach(a=>a.onclick=()=>{menu.open=false;});
document.addEventListener('pointerdown',e=>{if(!menu.contains(e.target))menu.open=false;});
menu.addEventListener('keydown',e=>{if(e.key==='Escape'){menu.open=false;menu.querySelector('summary').focus();}});
const reveal=new IntersectionObserver(entries=>entries.forEach(e=>e.target.classList.toggle('away',!e.isIntersecting)),{rootMargin:'-4% 0px -2%'});
all('.intro,.wide-intro,.scene').forEach(el=>reveal.observe(el));
})();
