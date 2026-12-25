(() => {
 const page=location.pathname.split('/').pop();
 const athlete=['atleta-2027.html','kenia-2027.html','conquistas-2027.html','pagamento-2027.html'];
 const admin=['admin-core-2027.html','premiacoes-2027.html'];
 const panel=document.createElement('aside'); panel.className='pwa-status';
 const status=document.createElement('span'); status.setAttribute('role','status'); panel.append(status);
 const refresh=()=>{status.textContent=navigator.onLine?'Online':'Offline — envios indisponíveis';}; refresh(); addEventListener('online',refresh); addEventListener('offline',refresh);
 const install=document.createElement('button'); install.type='button'; install.textContent='Instalar app'; panel.append(install); let prompt;
 addEventListener('beforeinstallprompt',e=>{e.preventDefault();prompt=e;});
 install.onclick=async()=>{if(prompt){await prompt.prompt();prompt=null;}else alert('No iPhone: Safari > Compartilhar > Adicionar à Tela de Início. Em outros navegadores, procure Instalar aplicativo no menu.');};
 if(matchMedia('(display-mode: standalone)').matches || navigator.standalone) install.hidden=true;
 addEventListener('appinstalled',()=>{install.hidden=true;}); document.body.prepend(panel);
 if(athlete.includes(page)||admin.includes(page)){
 const nav=document.createElement('nav'); nav.className='pwa-nav'; nav.setAttribute('aria-label','Navegação do aplicativo');
 const links=admin.includes(page)?[['admin-core-2027.html','Gestão'],['premiacoes-2027.html','Prêmios'],['home-2027.html','Início']]:[['atleta-2027.html','Atleta'],['kenia-2027.html','Kênia'],['conquistas-2027.html','Conquistas'],['pagamento-2027.html','PIX'],['home-2027.html','Início']];
 for(const [href,label] of links){const a=document.createElement('a');a.href=href;a.textContent=label;if(href===page)a.setAttribute('aria-current','page');nav.append(a);} document.body.append(nav);document.body.classList.add('pwa-has-nav');}
 if('serviceWorker' in navigator){navigator.serviceWorker.register('./service-worker.js',{scope:'./'}).then(reg=>{const offer=()=>{if(!reg.waiting)return;const b=document.createElement('button');b.textContent='Atualizar app';b.onclick=()=>{if(confirm('Salve seus dados antes de atualizar. Continuar?')){navigator.serviceWorker.addEventListener('controllerchange',()=>location.reload(),{once:true});reg.waiting?.postMessage('ACTIVATE_UPDATE');}};panel.append(b);};offer();reg.addEventListener('updatefound',()=>{reg.installing?.addEventListener('statechange',offer);});}).catch(()=>{status.textContent+=' • instalação indisponível';});}
})();