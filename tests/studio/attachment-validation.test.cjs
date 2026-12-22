const {test}=require('node:test'),assert=require('node:assert/strict');
const path=require('node:path');
const load=()=>import(path.join(__dirname,'../../supabase/functions/pintart-email-dispatch/attachment-test.mjs'));
const payload={to:[{email:'pintartesmalteriaa@gmail.com'}],tags:['pintart-attachment-test']};
test('synthetic validation generates valid PDF and ZIP, and rejects external recipient',async()=>{
 const {prepareAttachmentTest}=await load(),msg=await prepareAttachmentTest({attachment_test:true,payload});
 assert.equal(msg.attachment.length,2);assert.equal(Buffer.from(msg.attachment[0].content,'base64').subarray(0,5).toString(),'%PDF-');
 const zip=Buffer.from(msg.attachment[1].content,'base64');
 assert.equal(zip.subarray(0,2).toString(),'PK');assert.ok(zip.includes(Buffer.from('manifesto.json')));
 assert.ok(zip.includes(Buffer.from('TESTE-FICTICIO')));
 await assert.rejects(prepareAttachmentTest({attachment_test:true,payload:{...payload,to:[{email:'other@example.com'}]}}));
 await assert.rejects(prepareAttachmentTest({attachment_test:false,payload}));
});
