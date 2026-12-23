(function(root){'use strict';
function createDemoAuth({now=Date.now}={}){let pending=null,session=null;return {
 async request(email){if(!/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email))throw Error('Informe um e-mail válido.');if(pending&&now()<pending.resendAt)throw Error('Aguarde antes de solicitar outro código.');pending={email,expires:now()+600000,resendAt:now()+60000,attempts:0};},
 async verify(email,code){if(!pending||pending.email!==email||now()>=pending.expires)throw Error('Código expirado ou indisponível. Solicite outro.');if(pending.attempts>=5)throw Error('Limite de tentativas. Solicite outro código.');pending.attempts++;if(code!=='12345678')throw Error('Código incorreto. Confira e tente novamente.');pending=null;session={email,demo:true};return session;},
 async getSession(){return session;},async signOut(){session=null;pending=null;}
};}
if(typeof module==='object')module.exports={createDemoAuth};else {if(root.CPV2027Config?.mode!=='demo')throw Error('Integração real ainda não habilitada.');root.CPV2027Auth=createDemoAuth();}
})(typeof window==='undefined'?globalThis:window);
