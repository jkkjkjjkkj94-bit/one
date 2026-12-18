/* ONE: private, opt-in mobile alerts. No offline cache or session data. */
self.addEventListener('install',event=>event.waitUntil(self.skipWaiting()));
self.addEventListener('activate',event=>event.waitUntil(self.clients.claim()));
self.addEventListener('push',event=>{
 let tag='one-message';
 try{const proposed=event.data?.json()?.tag;if(typeof proposed==='string'&&/^one-message-\d+$/.test(proposed))tag=proposed}catch{}
 event.waitUntil(self.registration.showNotification('ONE',{
  body:'Você recebeu uma mensagem da administração.',
  tag,icon:new URL('one-icon.svg',self.registration.scope).href,
  data:{type:'ONE_OPEN_NOTIFICATIONS'}
 }));
});
self.addEventListener('notificationclick',event=>{
 event.notification.close();
 event.waitUntil((async()=>{
  const target=new URL('./?notifications=1',self.registration.scope);
  const windows=await self.clients.matchAll({type:'window',includeUncontrolled:true});
  for(const client of windows){
   const url=new URL(client.url);
   if(url.origin===target.origin&&(url.pathname===target.pathname||url.pathname===target.pathname+'index.html')){
    client.postMessage({type:'ONE_OPEN_NOTIFICATIONS'});
    if('focus' in client)return client.focus();
   }
  }
  return self.clients.openWindow(target.href);
 })());
});
