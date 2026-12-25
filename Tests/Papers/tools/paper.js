// Fills in what repeats in a paper (head, foot, rows, running balance) and notes the lines of every marked place.
addEventListener('DOMContentLoaded',()=>{
  const pages=[...document.querySelectorAll('.page')],q=(s,r=document)=>[...r.querySelectorAll(s)];
  pages.forEach((pg,i)=>{
    for(const [id,where] of [['head','afterbegin'],['foot','beforeend']]){
      const t=document.getElementById(id);
      if(t&&!pg.hasAttribute('data-no-'+id))pg.insertAdjacentHTML(where,`<div class="${id}">`+t.innerHTML.replace(/\{p\}/g,i+1).replace(/\{n\}/g,pages.length)+'</div>')}});
  let bal=null,out=0,inn=0,start=0;
  const num=s=>parseFloat((s||'0').replace(/,/g,''))||0,f=n=>n.toLocaleString('en-US',{minimumFractionDigits:2,maximumFractionDigits:2});
  q('pre.rows').forEach(e=>{
    const c=(e.dataset.c||'').split(' ').filter(Boolean),b=e.dataset.bal!==undefined;
    if(e.dataset.bal){bal=start=num(e.dataset.bal)}
    const cell=(t,i,k)=>`<${k} class="${/r$/.test(c[i]||'')?'r':''}">${t}</${k}>`;
    const w=c.map(x=>`<col ${x[0]=='*'?'':`style="width:${parseFloat(x)}%"`}>`).join('');
    const h=e.dataset.h?'<thead><tr>'+e.dataset.h.split('|').map((t,i)=>cell(t,i,'th')).join('')+'</tr></thead>':'';
    const rows=e.innerHTML.trim().split('\n').map(l=>{const a=l.split('|').map(s=>s.trim());
      if(b){a[3]=a[3]||'';out+=num(a[2]);inn+=num(a[3]);bal+=num(a[3])-num(a[2]);a[4]=f(bal)}
      return '<tr>'+a.map((t,i)=>cell(t,i,'td')).join('')+'</tr>'}).join('');
    const t=document.createElement('table');t.className=e.className;t.innerHTML=`<colgroup>${w}</colgroup>${h}<tbody>${rows}</tbody>`;e.replaceWith(t)});
  const sums={start,out,in:inn,end:bal};q('[data-sum]').forEach(e=>e.textContent=f(sums[e.dataset.sum]));
  pages.forEach((pg,i)=>{
    if(pg.scrollHeight>pg.clientHeight+1||pg.scrollWidth>pg.clientWidth+1)pg.setAttribute('data-over',(pg.scrollHeight-pg.clientHeight)+'/'+(pg.scrollWidth-pg.clientWidth));
    const last=pg.querySelector(':scope>.foot');if(last){const p=last.previousElementSibling;pg.setAttribute('data-free',Math.round(last.getBoundingClientRect().top-p.getBoundingClientRect().bottom))}
    q('u[d]',pg).forEach(u=>{
      const lines=[];let y=null;const w=document.createTreeWalker(u,4);let n;
      while(n=w.nextNode())for(const m of n.data.matchAll(/\S+/g)){
        const r=document.createRange();r.setStart(n,m.index);r.setEnd(n,m.index+m[0].length);
        for(const [k,x] of [...r.getClientRects()].entries()){
          if(k&&r.getClientRects().length>1&&Math.abs(x.top-y)>4){ // a word broken at its hyphen
            const s=lines[lines.length-1],cut=s.lastIndexOf('-');lines[lines.length-1]=s.slice(0,cut+1);lines.push(s.slice(cut+1));y=x.top;continue}
          if(k)continue;
          const sp=/\s/.test(n.data[m.index-1]||(m.index?'':' '))&&!u.hasAttribute('tight')?' ':'';
          if(y===null||Math.abs(x.top-y)>4)lines.push(m[0]);else lines[lines.length-1]+=sp+m[0];y=x.top}}
      u.setAttribute('lines',JSON.stringify(lines));u.setAttribute('page',i+1)})})});
