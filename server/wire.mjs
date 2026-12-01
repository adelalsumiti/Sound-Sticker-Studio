export function varint(n){
 if(!Number.isSafeInteger(n)||n<0)throw new Error('invalid varint');
 const b=[];while(n>=128){b.push((n%128)|128);n=Math.floor(n/128);}b.push(n);return Buffer.from(b);
}
export function fieldBytes(field,bytes){const b=Buffer.from(bytes);return Buffer.concat([varint(field*8+2),varint(b.length),b]);}
export function soundWrapper(sticker,audio){const augmented=Buffer.concat([Buffer.from(sticker),varint(24*8),varint(0),fieldBytes(26,audio)]);return fieldBytes(1,fieldBytes(26,augmented));}
export function installSoundEncoder(proto){
 const original=proto.Message.encode,entries=new Map();
 const key=sticker=>{const hash=sticker?.fileEncSha256??sticker?.fileSha256;return hash?Buffer.from(hash).toString('hex'):null;};
 proto.Message.encode=function(message,writer){
 const id=key(message?.stickerMessage),entry=id&&entries.get(id);
 if(!entry||entry.expires<Date.now())return original.call(this,message,writer);
 const plain={...message};delete plain.stickerMessage;
 const output=original.call(this,plain,writer);
 return output.uint32(134*8+2).bytes(soundWrapper(proto.Message.StickerMessage.encode(message.stickerMessage).finish(),proto.Message.AudioMessage.encode(entry.audio).finish()));
 };
 return {register(sticker,audio){const id=key(sticker);if(!id)throw new Error('missing sticker hash');for(const [k,v] of entries)if(v.expires<Date.now())entries.delete(k);entries.set(id,{audio,expires:Date.now()+3600000});if(entries.size>100)entries.delete(entries.keys().next().value);}};
}
