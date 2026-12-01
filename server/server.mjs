import http from 'node:http';
import {randomBytes,timingSafeEqual} from 'node:crypto';
import {mkdtemp,rm,readFile,mkdir} from 'node:fs/promises';
import {createWriteStream} from 'node:fs';
import {join} from 'node:path';
import {tmpdir} from 'node:os';
import {pipeline} from 'node:stream/promises';
import {Transform} from 'node:stream';
import {fileURLToPath} from 'node:url';
import makeWASocket,{useMultiFileAuthState,DisconnectReason,prepareWAMessageMedia,generateWAMessageFromContent,jidNormalizedUser,proto} from '@whiskeysockets/baileys';
import pino from 'pino';
import qr from 'qrcode-terminal';
import {convert,validateTrim,run} from './media.mjs';
import {installSoundEncoder} from './wire.mjs';
const host=process.env.SOUND_STICKER_LAN==='1'?'0.0.0.0':'127.0.0.1',port=8787,max=40*1024*1024;
const token=randomBytes(24).toString('hex'),logger=pino({level:'silent'}),encoder=installSoundEncoder(proto);
const authPath=new URL('./auth/',import.meta.url);
await mkdir(authPath,{recursive:true,mode:0o700});
const {state,saveCreds}=await useMultiFileAuthState(fileURLToPath(authPath));
let socket,connected=false,busy=false,stop=false;
const recent=new Map();
function connect(){
 if(stop)return;
 const s=makeWASocket({auth:state,logger,markOnlineOnConnect:false,syncFullHistory:false,getMessage:async key=>recent.get(key.id)?.message});
 socket=s;s.ev.on('creds.update',saveCreds);
 s.ev.on('connection.update',({connection,qr:code,lastDisconnect})=>{
 if(socket!==s)return;
 if(code){console.log('Scan QR using WhatsApp Linked Devices:');qr.generate(code,{small:true});}
 if(connection==='open'){connected=true;console.log('WhatsApp connected.');}
 if(connection==='close'){connected=false;if(lastDisconnect?.error?.output?.statusCode===DisconnectReason.loggedOut){stop=true;console.log('Logged out.');}else if(!stop)setTimeout(connect,2500);}
 });
}
await run('ffmpeg',['-version']);await run('ffprobe',['-version']);
console.log('Bridge: http://'+host+':'+port+'\nToken: '+token);
if(host==='0.0.0.0')console.warn('Unencrypted LAN mode. Never expose publicly.');
connect();
function json(res,code,data){if(!res.destroyed&&!res.headersSent){res.writeHead(code,{'Content-Type':'application/json; charset=utf-8','Cache-Control':'no-store'});res.end(JSON.stringify(data));}}
function authorized(req){const supplied=Buffer.from(req.headers.authorization||''),expected=Buffer.from('Bearer '+token);return supplied.length===expected.length&&timingSafeEqual(supplied,expected);}
const server=http.createServer(async(req,res)=>{
 if(!authorized(req)){json(res,401,{error:'رمز الاتصال غير صحيح.'});req.resume();return;}
 const url=new URL(req.url,'http://localhost');
 if(req.method==='GET'&&url.pathname==='/status'){json(res,200,{connected,busy});return;}
 if(req.method!=='POST'||url.pathname!=='/send'){json(res,404,{error:'المسار غير متاح.'});req.resume();return;}
 if(!connected||!socket?.user){json(res,503,{error:'اربط واتساب أولاً.'});req.resume();return;}
 if(busy){json(res,409,{error:'توجد عملية قيد التنفيذ.'});req.resume();return;}
 const size=Number(req.headers['content-length']);
 if(!Number.isSafeInteger(size)||size<1||size>max){json(res,413,{error:'الحد الأقصى 40 MiB.'});req.resume();return;}
 const start=Number(url.searchParams.get('start')??'0'),duration=Number(url.searchParams.get('duration')??'5');
 try{validateTrim(start,duration);}catch(e){json(res,400,{error:e.message});req.resume();return;}
 busy=true;let dir;
 try{
 dir=await mkdtemp(join(tmpdir(),'sound-sticker-'));const input=join(dir,'input.media');let received=0;
 await pipeline(req,new Transform({transform(chunk,_,cb){received+=chunk.length;cb(received>max?new Error('File too large'):null,chunk);}}),createWriteStream(input,{mode:0o600}));
 if(received!==size)throw new Error('Incomplete upload');
 const media=await convert(input,dir,start,duration),s=socket;
 if(!connected||!s?.user)throw new Error('WhatsApp disconnected');
 const options={upload:s.waUploadToServer,logger};
 const {audioMessage}=await prepareWAMessageMedia({audio:await readFile(media.audio),mimetype:'audio/ogg; codecs=opus',ptt:false,seconds:Math.ceil(media.duration)},options);
 const {stickerMessage}=await prepareWAMessageMedia({sticker:await readFile(media.webp),mimetype:'image/webp'},options);
 if(!audioMessage||!stickerMessage)throw new Error('Media preparation failed');
 stickerMessage.isAnimated=true;encoder.register(stickerMessage,audioMessage);
 const jid=jidNormalizedUser(s.user.id),msg=generateWAMessageFromContent(jid,{stickerMessage},{userJid:s.user.id,logger});
 for(const [k,v] of recent)if(v.expires<Date.now())recent.delete(k);
 recent.set(msg.key.id,{message:msg.message,expires:Date.now()+3600000});
 if(recent.size>100)recent.delete(recent.keys().next().value);
 await s.relayMessage(jid,msg.message,{messageId:msg.key.id});
 json(res,200,{submitted:true,id:msg.key.id,detail:'تم إرسال الطلب؛ تحقق من وصول الملصق وتشغيل الصوت في محادثة نفسك.'});
 }catch(e){console.error('Conversion/send failed:',e.message);json(res,500,{error:e.message||'فشل الإنشاء أو الإرسال.'});}
 finally{if(dir)await rm(dir,{recursive:true,force:true}).catch(()=>{});busy=false;}
});
server.requestTimeout=120000;server.headersTimeout=15000;server.listen(port,host);
process.on('SIGINT',()=>{stop=true;server.close();socket?.end?.(undefined);process.exit(0);});
