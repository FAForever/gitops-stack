// Private cluster listener only. Never route through the wiki's public hostname.
const http = require('node:http')
const {timingSafeEqual} = require('node:crypto')
function server(db, token){
  if(!token || token.trim().length<40)throw Error('Missing dedicated bearer token')
  const expected=Buffer.from('Bearer '+token.trim())
  return http.createServer({requestTimeout:10000,headersTimeout:5000}, async(req,res)=>{
    const send=(status,body={})=>{
      res.writeHead(status,{'Content-Type':'application/json','Cache-Control':'no-store'})
      res.end(JSON.stringify(body))
    }
    if(req.url!=='/delete-by-faf-id'||req.method!=='POST')return send(404)
    const provided=Buffer.from(req.headers.authorization||'')
    if(provided.length!==expected.length||!timingSafeEqual(expected,provided))return send(401)
    if(!/^application\/json(?:;|$)/i.test(req.headers['content-type']||''))return send(415)
    let fafId
    try{
      let body=''
      for await(const chunk of req){
        if(body.length+chunk.length>256)return send(413)
        body+=chunk
      }
      const input=JSON.parse(body)
      fafId=input.fafId
      if(Object.keys(input).length!==1||!Number.isInteger(fafId)||fafId<=0||fafId>2147483647)return send(400)
    }catch{return send(400)}
    try{
      const result=await db.query('select faf.delete_account($1::integer) as status',[fafId])
      const status=result.rows[0].status
      if(status!=='deleted'&&status!=='absent')throw Error('Unexpected outcome')
      send(200,{fafId,status})
    }catch{send(503)}
  })
}
module.exports=server
if(require.main===module){
  const {Pool}=require('/wiki/backend/node_modules/pg')
  const fs=require('node:fs')
  const read=k=>fs.readFileSync('/etc/faf-deletion/'+k,'utf8').trim()
  const db=new Pool({host:process.env.DB_HOST,database:'wikijs3',user:'faf_wiki_deletion',password:read('db'),
    max:2,connectionTimeoutMillis:3000,statement_timeout:8000,lock_timeout:3000})
  server(db,read('token')).listen(3101,process.env.LISTEN_HOST||'127.0.0.1')
}
