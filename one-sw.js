/* Retired legacy push worker. This version never displays a notification. */
self.addEventListener('install',event=>event.waitUntil(self.skipWaiting()));
self.addEventListener('activate',event=>event.waitUntil((async()=>{
 try{const sub=await self.registration.pushManager?.getSubscription();if(sub)await sub.unsubscribe()}catch{}
 try{for(const notice of await self.registration.getNotifications())notice.close()}catch{}
 await self.registration.unregister();
})()));
