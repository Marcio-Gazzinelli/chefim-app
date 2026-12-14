import test from 'node:test';
import assert from 'node:assert/strict';
import worker from '../src/index.js';

async function run(t,{anonymous=false,scale=false,code='ok',secret=true}={}){
  const ops=[];
  const id=crypto.randomUUID();
  let calls=0;
  t.mock.method(globalThis,'fetch',async(url,init)=>{
    if(String(url).endsWith('/auth/v1/user'))return Response.json({id:'u',email:'teste@example.com',is_anonymous:anonymous});
    const body=JSON.parse(init.body);
    assert.equal(body.u,'u');
    assert.equal(body.rid,scale?null:id);
    ops.push(body.op);
    return Response.json({code,result:code==='replay'?{receita:{nome:'Arroz'}}:null});
  });
  const limit=async()=>({success:true});
  const env={SUPABASE_URL:'https://example.com',SUPABASE_PUBLISHABLE_KEY:'test',SUPABASE_SERVICE_ROLE_KEY:secret?'test':null,
    RECIPE_RATE_LIMITER:{limit},SCALE_RATE_LIMITER:{limit}, AI:{run:async()=>{calls++;throw Object.assign(new Error('rate limit'),{status:429});}}};
  const req=new Request('https://example.org/recipes/adapt',{method:'POST',headers:{Authorization:'Bearer test','Idempotency-Key':id},
   body:JSON.stringify({produtos:[{nome:'Arroz'}],modo:'direta',...(scale?{receita_base:{}}:{})})});
  const res=await worker.fetch(req,env);
  return [res.status,ops,calls];
}
for(const [label,opt,expected] of [
 ['visitante recusado',{anonymous:true},[401,[],0]],
 ['sem segredo falha fechada',{secret:false},[503,[],0]],
 ['limite diário',{code:'daily_limit'},[409,['reserve'],0]],
 ['escala bloqueada sem débito',{scale:true,code:'premium'},[403,['scale'],0]],
 ['reenvio sem nova chamada à IA',{code:'replay'},[200,['reserve'],0]],
 ['pedido em andamento',{code:'busy'},[409,['reserve'],0]]
])test(label,async t=>assert.deepEqual(await run(t,opt),expected));
test('falha da IA libera a reserva',async t=>{
 const [status,ops,calls]=await run(t);
 assert.ok(status>=400);
 assert.deepEqual(ops,['reserve','release']);
 assert.ok(calls>0);
});
