"use strict";
const {test}=require("node:test"),assert=require("node:assert/strict"),fs=require("node:fs"),path=require("node:path");
function load(name){const m={exports:{}};new Function("module","exports",fs.readFileSync(path.join(__dirname,"../../client/public/studio",name+".js"),"utf8"))(m,m.exports);return m.exports}
const rec=load("recurring"),rules=load("rules"),phone=load("phone");
const today="2026-12-20",config={id:"seq",client:"c",service:"s",weekday:5,start:"2027-01-01",end:"2027-12-31",time:"14:00",frequency:4};
const state=()=>({settings:{start:"09:00",end:"18:00",days:"Segunda, quarta e quinta"},clients:[{id:"c",notes:"Demoro 30 minutos a mais no procedimento Manutenção"}],services:[{id:"s",name:"Manutenção",duration:60,price:100,active:true}],revisions:[],appointments:[]});
const generate=(c=config,existing=[])=>{let i=0;return rec.generate(c,today,existing,()=>"new-"+(++i))};
test("recorrência usa semanas exatas, não datas mensais, e ajusta meses bissextos",()=>{
 const dates=rec.dates(config,today);
 assert.equal(dates[0],"2027-01-01");assert.equal(dates[1],"2027-01-29");assert.equal(dates.at(-1),"2027-12-31");assert.equal(dates.length,14);
 assert.equal(rec.addMonths("2028-01-31",1),"2028-02-29");assert.equal(rec.addMonths("2027-01-31",1),"2027-02-28");
 assert.throws(()=>rec.dates({...config,end:"2033-01-01"},today),/até 5 anos/);
});
test("prévia considera duração adaptada, reservas pendentes e conflitos individuais",()=>{
 const s=state(),c={...config,end:"2027-02-28"},rows=generate(c);
 s.appointments.push({id:"busy",date:rows[1].date,time:"15:15",duration:30,status:"Pendente"});
 const before=JSON.stringify(s);
 let v=rec.review(s,c,rows,[],today,"10:00",rules);
 assert.equal(v.valid,true);assert.equal(v.rows[0].duration,90);assert.equal(v.rows[1].issues.length,0);assert.match(v.rows[1].warnings.join(),/sobreposição com outro atendimento/);assert.equal(v.rows[0].issues.length,0);
 assert.match(v.rows[0].warnings.join(),/fora da abertura online/);
 rows[1].time="16:00";v=rec.review(s,c,rows,[],today,"10:00",rules);assert.equal(v.valid,true);
 assert.equal(JSON.stringify(s),before);
 rows[1].date=rows[0].date;rows[1].time="14:30";v=rec.review(s,c,rows,[],today,"10:00",rules);assert.equal(v.valid,true);assert.match(v.rows[0].warnings.join(),/dentro da sequência/);
 assert.equal(rec.review(s,c,[],[],today,"10:00",rules).valid,false);
});
test("proposta individual preserva outros horários, preço e duração original",()=>{
 const s=state(),c={...config,end:"2027-02-28"},rows=generate(c),v=rec.review(s,c,rows,[],today,"10:00",rules);
 s.appointments=v.rows.map(row=>rec.makeAppointment(row,c,"Pendente"));
 const a=s.appointments[0],original=JSON.stringify(s);
 const review=rec.review(s,c,[{id:a.id,existingId:a.id,date:"2027-01-02",time:"15:00"}],[a.id],today,"10:00",rules);
 assert.equal(review.valid,true);assert.equal(review.rows[0].duration,90);assert.equal(review.rows[0].price,100);
 const plan=rec.plan(c,review,[a.id],s,"plan",false,"2026-12-20T00:00:00Z");
 assert.deepEqual(plan.moves,[{appointmentId:a.id,oldDate:a.date,oldTime:"14:00",newDate:"2027-01-02",newTime:"15:00"}]);assert.deepEqual(plan.add,[]);assert.deepEqual(plan.cancel,[]);
 assert.equal(JSON.stringify(s),original);
});
test("alteração futura identifica datas removidas e novas sem gravar parcialmente",()=>{
 const s=state(),c={...config,end:"2027-02-28"},v=rec.review(s,c,generate(c),[],today,"10:00",rules);
 s.appointments=v.rows.map(row=>rec.makeAppointment(row,c,"Confirmado"));
 const targets=s.appointments.map(a=>a.id);
 const revised={...c,frequency:2,time:"10:00"},rows=generate(revised,s.appointments);rows.splice(1,1);
 const review=rec.review(s,revised,rows,targets,today,"10:00",rules);
 const plan=rec.plan(revised,review,targets,s,"plan",true,"2026-12-20T00:00:00Z");
 assert.equal(review.valid,true);assert.deepEqual(plan.cancel,[targets[1]]);assert.equal(plan.meta.frequency,2);assert.ok(plan.add.length);assert.ok(plan.moves.length);
});
test("telefones canônicos usam +55 e DDD, e recusam códigos estrangeiros ou números incompletos",()=>{
 for(const p of ["(47) 99999-0000","+55 (47) 99999-0000","5547999990000"])assert.equal(phone.normalize(p),"+5547999990000");
 assert.equal(phone.normalize("55 99999-0000"),"+5555999990000");
 for(const p of ["999990000","+1 212 555 0100","+55 00 99999-0000","+55"])assert.throws(()=>phone.normalize(p,true),/telefone|Brasil/);
 assert.equal(phone.normalize("+55"),"");assert.equal(phone.actualEmail("portal-abc@pintart.invalid"),"");
});
