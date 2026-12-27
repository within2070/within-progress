// Node-only model of a panel host. No browser, UI automation, network or user files.
'use strict';
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const src = fs.readFileSync(path.resolve(__dirname,'../../plugins/within-progress/view.html'),'utf8');
const body = src.split('<script>')[1].split('</script>')[0];

class Element {
  constructor(tag) {
    this.tag=tag; this.children=[]; this.events={}; this.attr={}; this.dataset={};
    this.classList={toggle:(k,v)=>{this[k]=v;}}; this.style={setProperty:(k,v)=>{this.style[k]=v;}};
    this.scrollTop=0;
  }
  setAttribute(key,val) {this.attr[key]=val;}
  append(...nodes) {this.children.push(...nodes.flatMap(n=>n.tag==='fragment'?n.children:[n]));}
  replaceChildren(...nodes) {this.children=[];this.append(...nodes);}
  contains(t) {return t===this || this.children.some(c=>c.contains(t));}
  querySelectorAll(sel) {
    const items=this.children.flatMap(c=>[c,...c.querySelectorAll('*')]);
    return items.filter(c=>sel==='*'||sel===c.tag||(sel==='details[open]'&&c.tag==='details'&&c.open));
  }
  querySelector(sel) {return this.querySelectorAll(sel)[0];}
  addEventListener(event,fn) {this.events[event]=fn;}
  fire(event,args={}) {this.events[event]({target:this,pointerType:'mouse',preventDefault(){},...args});}
  getBoundingClientRect() {return {height:80,top:0,bottom:80,width:this.clientWidth};}
  focus(){this.focused=true;}
}
function book(n) {
  const items=Array.from({length:120},(_,i)=>({id:'T'+i,done:i<n,label:'任务 '+i+'。<b>只作文本</b>'}));
  return {groups:[{name:'阶段',items}],stamp:'11:24',total:120,done:n,state:'已暂停',goal:'核实延迟',task:'已暂停 · 核实延迟',next:'测试',blocker:''};
}
function widget(local=null) {
  const elements={};
  for(const row of src.matchAll(/<([a-z]+)[^>]* id="([^"]+)"[^>]*>/g)) {
    const e=elements[row[2]]=new Element(row[1]);e.hidden=row[0].includes('hidden');
  }
  const doc=Object.assign(new Element('document'),{
    getElementById:id=>{assert.ok(elements[id],id);return elements[id];},
    documentElement:new Element('html'),createElement:tag=>new Element(tag),
    createElementNS:(_,tag)=>new Element(tag),createTextNode:()=>new Element('text'),
    createDocumentFragment:()=>new Element('fragment')
  });
  const events=[],parent={postMessage:m=>events.push(m)};
  const win=Object.assign(new Element('window'),{parent});
  let clock=0; const jobs=new Map();
  const setTimeout=(fn,ms)=>{jobs.set(++clock,{fn,ms});return clock;};
  const tick=ms=>{for(const [id,job] of jobs) if(job.ms<=ms) {jobs.delete(id);job.fn();}};
  vm.runInNewContext(body.replace('/*WITHIN_SNAPSHOT*/null',JSON.stringify(local)),{
    document:doc,window:win,setTimeout,clearTimeout:id=>jobs.delete(id)
  },{timeout:2000});
  const receive=(message,source=parent)=>win.fire('message',{source,data:{jsonrpc:'2.0',...message}});
  const calls=()=>events.filter(e=>e.method==='tools/call');
  return {elements,receive,tick,events,doc,calls,resize(width) {
    elements.rings.clientWidth=width;win.fire('resize');
  }};
}

const {elements:u,receive,tick,events,doc,calls}=widget();
const btn=u.switch, popup=u.panel;
assert.equal(events[0].method,'ui/initialize');
receive({id:events[0].id,result:{hostContext:{theme:'dark'}}});
assert.equal(events[1].method,'ui/notifications/initialized');
const result=n=>({_meta:{withinProgress:book(n)}});
receive({method:'ui/notifications/tool-result',params:result(42)});
assert.equal(u.pct.textContent,'35%');
assert.equal(u.rings.querySelectorAll('svg').length,1);
assert.equal(u.rings.querySelectorAll('path').length,0);
assert.equal(u.rings.querySelector('text').textContent,'35%');
assert.equal(u.list.querySelectorAll('summary').length,120);
assert.equal(u.list.querySelectorAll('path').length,42);
assert.equal(u.list.querySelectorAll('b').length,0);
assert.ok(popup.hidden&&u.target.hidden);
btn.fire('pointerenter');tick(140);assert.ok(!popup.hidden);
assert.equal(calls().length,1);
const reply={id:calls()[0].id,result:result(43)};
receive(reply,{});assert.equal(u.pct.textContent,'35%');
receive(reply);assert.equal(u.pct.textContent,'35.8%');
assert.equal(u.rings.querySelectorAll('path').length,0);
assert.equal(u.rings.querySelector('text').textContent,'36%');
assert.equal(u.rings.querySelectorAll('circle').length,2);
btn.fire('pointerleave');u.stamp.fire('pointerenter');tick(300);
u.stamp.fire('pointerleave');popup.fire('pointerenter');tick(300);assert.ok(!popup.hidden);
popup.fire('pointerleave');tick(300);assert.ok(popup.hidden);
btn.fire('pointerenter');btn.fire('click');tick(300);
assert.ok(popup.hidden&&!u.target.hidden&&u.scale.hidden);
assert.equal(u.goal.textContent,'核实延迟');
btn.fire('click');assert.ok(!u.scale.hidden&&u.target.hidden);
assert.equal(calls().length,2);
receive({id:calls()[1].id,result:{isError:true}});
assert.ok(!u.warning.hidden);assert.equal(u.pct.textContent,'35.8%');
doc.fire('keydown',{key:'ArrowDown',target:btn});assert.ok(!popup.hidden);
assert.ok(u.list.querySelector('summary').focused);
doc.fire('keydown',{key:'Escape'});assert.ok(popup.hidden&&btn.focused);
receive({id:calls().at(-1).id,result:result(120)});
assert.equal(u.rings.querySelectorAll('path').length,1);assert.ok(u.warning.hidden);
assert.equal(u.rings.querySelectorAll('text').length,0);
assert.equal(u.pct.textContent,'100%');
btn.fire('pointerenter',{pointerType:'touch'});tick(300);assert.ok(popup.hidden);
u.reveal.fire('click');assert.ok(!popup.hidden);u.reveal.fire('click');assert.ok(popup.hidden);
receive({method:'ui/resource-teardown',id:88});assert.equal(events.at(-1).id,88);
const plain=widget(book(0));
assert.equal(plain.elements.pct.textContent,'0%');
assert.equal(plain.elements.rings.querySelectorAll('path').length,0);
plain.elements.switch.fire('pointerenter');plain.tick(300);assert.ok(!plain.elements.panel.hidden);
assert.ok(plain.elements.refresh.hidden && plain.elements.floatRow.hidden);assert.equal(plain.events.length,0);
const live=widget();
live.receive({id:live.events[0].id,result:{hostContext:{}}});
assert.equal(live.calls().length,0);
assert.ok(!live.elements.floatRow.hidden);
live.elements.float.fire('click');live.elements.float.fire('click');
assert.equal(live.calls().length,1);
assert.equal(live.calls()[0].params.name,'open_progress_window');
assert.equal(JSON.stringify(live.calls()[0].params.arguments),'{}');
live.receive({id:live.calls()[0].id,result:{structuredContent:{requested:true}}},{});
assert.ok(live.elements.float.disabled);
live.receive({id:live.calls()[0].id,result:{structuredContent:{requested:true}}});
assert.ok(!live.elements.float.disabled && live.elements.floatStatus.textContent.includes('已请求'));
live.elements.float.fire('click');
live.receive({id:live.calls()[1].id,error:{code:-32601}});
assert.ok(live.elements.floatStatus.textContent.includes('未确认'));
live.elements.float.fire('click');live.tick(12100);
assert.ok(!live.elements.float.disabled);
console.log('PASS · native launch is click-only, no duplicate, isolated from previews, timeout fallback');
console.log('PASS · status, hover transfer, toggle, disclosure, keyboard, touch, snapshots, app-only refresh, failure and teardown');

function verify(panel,note,width) {
  const rings=panel.elements.rings, items=note.groups.flatMap(g=>g.items);
  panel.resize(width);
  const marks=rings.querySelectorAll('svg');
  const grouped=items.length>20;
  const units=grouped?note.groups.filter(g=>g.items.length).map(g=>g.items):items.map(i=>[i]);
  assert.equal(marks.length,units.length);
  assert.equal(rings.stages,grouped);
  const n=units.length,d=grouped?28:15;
  assert.equal(rings.children.length,1);
  assert.equal(parseFloat(rings.style['--row-width']),n*d+(n-1)*(grouped?5:4)+(grouped?0:3*Math.floor((n-1)/5)));
  assert.equal(parseFloat(rings.style['--diameter']),d);
  const list=panel.elements.list.querySelectorAll('summary');
  assert.equal(list.length,items.length);
  for(const [i,row] of list.entries()) assert.equal(!!row.querySelector('path'),items[i].done);
  for (const [i,icon] of marks.entries()) {
    assert.equal(icon.dataset.index,String(i));
    const group=units[i], done=group.filter(r=>r.done).length;
    assert.equal(!!icon.querySelector('path'),done===group.length);
    const arc=icon.querySelectorAll('circle').find(c=>c.attr['stroke-dasharray']);
    if(done>0 && done<group.length) {
      assert.ok(arc);
      assert.ok(Math.abs(parseFloat(arc.attr['stroke-dasharray'])-100*done/group.length)<1e-7);
    } else assert.equal(arc,undefined);
  }
}
function sparse(n) {
  const data=book(0);
  const items=Array.from({length:n},(_,i)=>({id:'',label:'同名',done:i%3===1||i===n-1}));
  return {...data,total:n,done:items.filter(t=>t.done).length,
    groups:[{name:'重复',items:items.slice(0,4)},{name:'重复',items:items.slice(4)}]};
}
for(const n of [1,4,5,9,10,11,12,15,19,20,21,42,120,121,300,3000]) {
  const note=sparse(n),panel=widget(note);
  for(const width of [310,180,49,11,64,400]) verify(panel,note,width);
  if(n===120) assert.equal(panel.elements.rings.querySelectorAll('svg').length,2);
  if(n===12) {
    assert.equal(panel.elements.rings.children.length,1);
    const large=parseFloat(panel.elements.rings.style['--diameter']);
    panel.resize(150);
    assert.equal(panel.elements.rings.children.length,1);
    assert.equal(parseFloat(panel.elements.rings.style['--diameter']),large);
    panel.resize(90);
    assert.equal(panel.elements.rings.children.length,1);
  }
}
const follow=widget();
follow.receive({id:follow.events[0].id,result:{hostContext:{}}});
const snap=sparse(12);
const sendSnap=()=>follow.receive({method:'ui/notifications/tool-result',params:{_meta:{withinProgress:snap}}});
sendSnap();verify(follow,snap,250);
// Swapping statuses must repaint the two corresponding positions, even at identical totals.
snap.groups[0].items[1].done=false;
snap.groups[1].items[1].done=true;
sendSnap();verify(follow,snap,250);
follow.elements.switch.fire('pointerenter');
const hovered=follow.elements.rings.querySelectorAll('svg')[5];
hovered.fire('pointerenter');follow.tick(210);
assert.equal(follow.elements.list.querySelectorAll('details')[5].targeted,true);
hovered.fire('pointerleave');
assert.equal(follow.elements.list.querySelectorAll('details')[5].targeted,false);
follow.elements.switch.fire('click');
follow.resize(90);follow.elements.switch.fire('click');
assert.equal(follow.elements.rings.children.length,1);
verify(follow,snap,90);
console.log('PASS · original positions, empty and identical IDs, non-contiguous checks, reverse changes, hover, 1–3000 items and narrow-to-wide resize');
const changing=widget();
const change=data=>changing.receive({method:'ui/notifications/tool-result',params:{_meta:{withinProgress:data}}});
for(const n of [19,20,21,20,21]) {
  const data=sparse(n);
  change(data);verify(changing,data,280);
  assert.equal(changing.elements.rings.querySelectorAll('svg').length,n>20?2:n);
}
const stages=changing.elements;
stages.switch.fire('pointerenter');
stages.rings.querySelectorAll('svg')[1].fire('pointerenter');changing.tick(170);
assert.equal(stages.list.querySelectorAll('section')[1].targeted,true);
const uneven={...book(0),total:21,done:2,groups:[
  {name:'完毕',items:[{label:'已验',id:'',done:true}]},
  {name:'进行中',items:Array.from({length:20},(_,i)=>({label:'步骤',id:'',done:i===0}))}
]};
change(uneven);verify(changing,uneven,280);
assert.equal(stages.pct.textContent,'9.5%');
assert.equal(stages.rings.querySelector('text').textContent,'5%');
assert.equal(stages.rings.querySelectorAll('path').length,1);
const many={...book(0),total:41,done:1,groups:Array.from({length:41},(_,i)=>({
  name:'同名',items:[{label:'任务',id:'',done:i===40}]
}))};
change(many);verify(changing,many,280);
assert.equal(stages.pager,undefined);
assert.equal(stages.rings.children.length,1);
assert.equal(stages.rings.querySelectorAll('svg').length,41);
assert.equal(stages.rings.querySelectorAll('path').length,1);
stages.rings.querySelectorAll('svg')[40].fire('pointerenter');changing.tick(170);
assert.equal(stages.list.querySelectorAll('section')[40].targeted,true);
change(sparse(20));
assert.equal(stages.rings.querySelector('svg').dataset.index,'0');
change(book(119));
assert.equal(stages.rings.querySelectorAll('path').length,0);
assert.equal(stages.rings.querySelector('text').textContent,'99%');
console.log('PASS · live 20/21 regroup and reverse, one and many stages, precise percentages, hover target, single row without paging and weighted progress');
for(const input of process.argv.slice(2)) {
  const note=JSON.parse(fs.readFileSync(input,'utf8'));
  const panel=widget(note);
  for(const width of [180,270,430]) verify(panel,note,width);
}
if(process.argv.length>2) console.log('PASS · all supplied notes in the sidebar renderer',process.argv.length-2);
