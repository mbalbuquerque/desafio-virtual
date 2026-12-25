(function(root){'use strict';
const need=(v,m)=>{if(!v)throw Error(m)};
const eligible=e=>e.status==='CONFIRMADO'&&[100,200,300,400].includes(e.goal);
function results(s){return s.entries.filter(eligible).map(e=>{let total=0,date=null;for(const a of s.activities.filter(a=>a.entry===e.id&&a.status==='APROVADA').sort((a,b)=>a.date.localeCompare(b.date))){total+=Math.round(a.km*100);if(!date&&total>=e.goal*100)date=a.date}return {id:e.id,name:e.name,goal:e.goal,km:total/100,date}})}
function podium(s){const r=results(s).filter(x=>x.date);return r.map(x=>({...x,rank:1+r.filter(y=>y.goal===x.goal&&y.date<x.date).length})).sort((a,b)=>a.goal-b.goal||a.rank-b.rank)}
function snapshot(s){return JSON.stringify([s.season,s.entries,s.activities])}
function current(s,h){return h&&h.snapshot===snapshot(s)?h:null}
function homologate(s,h,closed,uuid,now=new Date().toISOString()){need(s.season==='2027-T1','Temporada inválida');need(!current(s,h),'Já homologada');need(closed,'Simule o encerramento');need(!s.activities.some(a=>a.status==='PENDENTE'),'Atividades pendentes');const rows=podium(s);need(!rows.some(x=>x.rank<=3&&rows.some(y=>y.id!==x.id&&y.goal===x.goal&&y.rank===x.rank)),'Empate no pódio');return {snapshot:snapshot(s),issued:now,rows:rows.map(x=>({...x,code:'DEMO-'+uuid(),medal:true,trophy:x.rank<=3}))}}
function achievements(s,id,h){const x=results(s).find(x=>x.id===id);if(!x)return [];const award=current(s,h)?.rows.find(r=>r.id===id);return [{name:'Primeiros passos',ok:x.km>0},...[25,50,75,100].map((p,i)=>({name:['Bronze','Prata','Ouro','Finisher'][i],ok:x.km*100>=x.goal*p})),{name:'Pódio homologado demo',ok:!!award?.trophy}]}
function deliver(s,h,id,type,now=new Date().toISOString()){need(current(s,h),'Homologação indisponível');const r=h.rows.find(x=>x.id===id);need(['medal','trophy'].includes(type)&&r?.[type]&&!r[type+'Delivered'],'Entrega indisponível');r[type+'Delivered']=now}
function verify(s,h,code){return current(s,h)?.rows.find(x=>x.code===code)||null}
const api={results,podium,current,homologate,achievements,deliver,verify};if(typeof module!=='undefined')module.exports=api;else root.CPVGam=api})(globalThis);
