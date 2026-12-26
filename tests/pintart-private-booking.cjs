const {test}=require('node:test'), assert=require('node:assert/strict'), fs=require('node:fs'), path=require('node:path'), vm=require('node:vm');
const base=path.join(__dirname,'..'), admin=fs.readFileSync(path.join(base,'client/public/studio/app.js'),'utf8'), customer=fs.readFileSync(path.join(base,'client/public/studio/cliente.js'),'utf8'), sql=fs.readFileSync(path.join(base,'supabase/migrations/20261226140000_private_online_booking.sql'),'utf8');
const take=(s,a,b)=>s.slice(s.indexOf(a),s.indexOf(b,s.indexOf(a)+a.length));
function setup(){
 const state={clients:[{id:'a',name:'Alice',phone:'+5547999999999',email:'alice@example.com',birth:'1990-01-01',last:'2026-12-01',cashback:45,notes:'privado',noshow:1,consent:true,slotAlerts:true,cancelNoticeHours:72},{id:'b',name:'Bia',phone:'+5547988888888',email:'bia@example.com',cashback:0,noshow:0}],appointments:[{id:'existing',client:'a',status:'Confirmado'}]};
 const ctx={state,structuredClone,archiveRows:()=>[],isArchived:()=>false,actualEmail:x=>x,normalizePhone:x=>x,field:(...x)=>x.join('|'),area:(...x)=>x.join('|'),check:(...x)=>x.join('|'),form:(title,html,submit)=>{ctx.html=html;ctx.submit=submit},document:{getElementById:()=>null},StudioRules:{number:Number},masterCommit:async(draft)=>{ctx.saved=draft;ctx.state=draft},notify:()=>{},id:()=> 'new'};
 vm.createContext(ctx);vm.runInContext(take(admin,'function clientForm(','function clientAttention('),ctx);return ctx;
}
test('individual setting defaults to available, persists a real boolean, and leaves the other customer and appointment untouched',async()=>{
 const c=setup(),original=structuredClone(c.state);vm.runInContext('clientForm("a")',c);
 assert.match(c.html,/onlineBookingBlocked\|Suspender agendamento online desta cliente \(privado\)\|false/);
 await c.submit({...original.clients[0],onlineBookingBlocked:'on'});
 assert.equal(c.saved.clients[0].onlineBookingBlocked,true);assert.deepEqual(c.saved.clients[1],original.clients[1]);assert.deepEqual(c.saved.appointments,original.appointments);
 assert.equal(c.saved.clients[0].cashback,45);assert.equal(c.saved.clients[0].notes,'privado');assert.equal(c.saved.clients[0].cancelNoticeHours,72);
 vm.runInContext('clientForm("a")',c);assert.match(c.html,/onlineBookingBlocked\|Suspender agendamento online desta cliente \(privado\)\|true/);
});
test('unblocking removes only the private flag without modifying appointments or permissions',async()=>{
 const c=setup();c.state.clients[0].onlineBookingBlocked=true;const original=structuredClone(c.state);vm.runInContext('clientForm("a")',c);const input={...original.clients[0]};delete input.onlineBookingBlocked;await c.submit(input);
 assert.equal(Object.hasOwn(c.saved.clients[0],'onlineBookingBlocked'),false);assert.deepEqual(c.saved.appointments,original.appointments);assert.equal(c.saved.clients[0].slotAlerts,true);
});
test('customer UI contains no private flag; empty availability shows the normal wait/full flow',()=>{
 assert.doesNotMatch(customer,/onlineBookingBlocked|Suspender agendamento online/);
 const ctx={};vm.createContext(ctx);vm.runInContext(take(customer,' function bookingSlotDisposition(',' function customerAddonSelection('),ctx);
 assert.equal(vm.runInContext('bookingSlotDisposition({slots:[]},{wait_open:false})',ctx),'unavailable');
 assert.equal(vm.runInContext('bookingSlotDisposition({slots:[]},{wait_open:true})',ctx),'wait');
 assert.equal(vm.runInContext('bookingSlotDisposition({slots:["10:00"]},{wait_open:true})',ctx),'available');
});
test('database migration validates the private boolean, uses authenticated client identity, and checks all booking pathways',()=>{
 assert.match(sql,/REVOKE ALL ON FUNCTION pintart_private.online_booking_blocked/);
 assert.match(sql,/c->>'id'=cid AND c->'onlineBookingBlocked'='true'::jsonb/);
 assert.match(sql,/r \? 'onlineBookingBlocked' and jsonb_typeof\(r->'onlineBookingBlocked'\) is distinct from 'boolean'/);
 assert.match(sql,/not pintart_private.online_booking_blocked\(p,cid\)\s+and coalesce\(pintart_private.portal_slot_available/);
 assert.match(sql,/action='request' and pintart_private.online_booking_blocked\(p,cid\)/);
 assert.match(sql,/if pintart_private.online_booking_blocked\(p,cid\) then return \(quote-'addons'\)\|\|jsonb_build_object\('slots','\[\]'::jsonb\)/);
 assert.match(sql,/if action='change_slots' then return jsonb_build_object\('slots','\[\]'::jsonb\)/);
 assert.match(sql,/action='wait_accept' then\s+if pintart_private.online_booking_blocked\(p,cid\)/);
 assert.match(sql,/where not pintart_private.online_booking_blocked\(p,w.client_id\)/);
 assert.match(sql,/n.kind in \('wait_offer','slot_available'\).*onlineBookingBlocked/);
 assert.match(sql,/cid:=pintart_private.portal_identity\(\)/);
 // No migration-level write, delete or alteration of customer records.
 assert.doesNotMatch(sql,/^\s*(ALTER TABLE|DROP TABLE|TRUNCATE)\b/im);
});
