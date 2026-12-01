import {spawn} from 'node:child_process';
import {stat} from 'node:fs/promises';
import {join} from 'node:path';
export function run(command,args,timeout=60000){
 return new Promise((resolve,reject)=>{
 const proc=spawn(command,args,{windowsHide:true,stdio:['ignore','pipe','pipe']});let out='',err='',settled=false;
 const finish=(error,result)=>{if(settled)return;settled=true;clearTimeout(timer);error?reject(error):resolve(result);};
 const timer=setTimeout(()=>{proc.kill();finish(new Error(command+': timeout'));},timeout);
 proc.stdout.on('data',d=>{if(out.length<65536)out+=d.toString();});
 proc.stderr.on('data',d=>{if(err.length<65536)err+=d.toString();});
 proc.on('error',e=>finish(e));proc.on('close',code=>finish(code===0?null:new Error(command+': '+(err.slice(-1200)||code)),out));
 });
}
export function validateTrim(start,duration){
 if(!Number.isFinite(start)||start<0||start>3600||!Number.isFinite(duration)||duration<0.5||duration>5)throw new Error('مدة المقطع يجب أن تكون من 0.5 إلى 5 ثوانٍ.');
}
export async function convert(input,dir,start,duration){
 validateTrim(start,duration);
 const info=JSON.parse(await run('ffprobe',['-v','error','-show_streams','-show_format','-of','json',input]));
 if(!info.streams?.some(s=>s.codec_type==='video'&&!s.disposition?.attached_pic))throw new Error('لا يوجد فيديو صالح.');
 if(!info.streams?.some(s=>s.codec_type==='audio'))throw new Error('الفيديو لا يحتوي على صوت.');
 const length=Number(info.format?.duration),clip=Math.min(duration,Number.isFinite(length)?length-start:duration);
 if(clip<0.5)throw new Error('المقطع المتاح أقصر من نصف ثانية.');
 const webp=join(dir,'sticker.webp'),audio=join(dir,'sound.ogg');
 const base=['-hide_banner','-loglevel','error','-nostdin','-y','-ss',String(start),'-i',input,'-t',String(clip)];
 let fits=false;
 for(const [fps,quality] of [[15,75],[12,60],[10,45],[8,30],[6,20]]){
 await run('ffmpeg',[...base,'-map','0:V:0','-an','-vf','fps='+fps+',scale=512:512:force_original_aspect_ratio=decrease,pad=512:512:(ow-iw)/2:(oh-ih)/2:color=black,setsar=1','-c:v','libwebp_anim','-loop','0','-quality',String(quality),'-compression_level','5',webp]);
 if((await stat(webp)).size<=500000){fits=true;break;}
 }
 if(!fits)throw new Error('حجم الملصق كبير. اختر مقطعاً أقصر.');
 await run('ffmpeg',[...base,'-map','0:a:0','-vn','-c:a','libopus','-ar','48000','-ac','1','-b:a','32k',audio]);
 return {webp,audio,duration:clip};
}
