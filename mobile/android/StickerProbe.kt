package com.soundstickerstudio.sound_sticker_studio
import android.app.Activity
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.provider.Settings
import android.util.Base64
import android.view.inputmethod.InputMethodManager
import androidx.core.content.FileProvider
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.security.MessageDigest
import java.util.UUID

object StickerProbe {
    const val NORMAL = "image/webp.wasticker"
    const val SOUND = "image/webp.wasticker.sound"
    fun target(pkg: String?) = pkg == "com.whatsapp" || pkg == "com.whatsapp.w4b"
    private fun prefs(c: Context) = c.getSharedPreferences("sticker_probe", Context.MODE_PRIVATE)
    private fun dir(c: Context) = File(c.cacheDir, "probe_samples")
    fun sticker(c: Context) = prefs(c).getString("sticker",null)?.let { File(dir(c),it) }?.takeIf { it.isFile }
    fun audio(c: Context) = prefs(c).getString("audio",null)?.let { File(dir(c),it) }?.takeIf { it.isFile }
    fun uri(c: Context,f: File): Uri = FileProvider.getUriForFile(c,c.packageName+".clipprovider",f)
    @Synchronized fun log(c: Context,line: String) {
        val p=prefs(c)
        val old=p.getString("log","")?:""
        val now=java.text.SimpleDateFormat("HH:mm:ss",java.util.Locale.US).format(java.util.Date())
        p.edit().putString("log",(old+now+" "+line.take(1500)+"\n").takeLast(16000)).apply()
    }
    fun report(c: Context)=prefs(c).getString("log","")?.ifBlank{"No results yet."}?:"No results yet."
    private fun clear(c: Context){
        dir(c).listFiles()?.forEach { f ->
            runCatching { c.revokeUriPermission(uri(c,f),Intent.FLAG_GRANT_READ_URI_PERMISSION) }
            f.delete()
        }
        prefs(c).edit().clear().apply()
    }
    private fun prepare(c: Context,path: String,audioPath: String?): String {
        val f=File(path)
        require(f.isFile && f.length() in 12L..500000L) {"اختر WebP لا يزيد عن 500 KB."}
        val bytes=f.readBytes()
        val raw=bytes.toString(Charsets.ISO_8859_1)
        require(raw.startsWith("RIFF") && raw.substring(8,12)=="WEBP") {"الملف ليس WebP صالحاً."}
        val hash=Regex("\"sound-sha256\"\\s*:\\s*\"([A-Za-z0-9+/=]+)\"").find(raw)?.groupValues?.get(1)
        val sound=audioPath?.let { p ->
            val a=File(p)
            require(a.isFile && a.length() in 4L..5000000L) {"ملف الصوت غير صالح أو كبير."}
            val data=a.readBytes()
            require(data.copyOfRange(0,4).toString(Charsets.US_ASCII)=="OggS") {"اختر Ogg/Opus."}
            val actual=Base64.encodeToString(MessageDigest.getInstance("SHA-256").digest(data),Base64.NO_WRAP)
            require(hash!=null && actual==hash) {"بصمة الصوت لا تطابق الملصق. أزل الصوت للاختبار بدونه."}
            data
        }
        clear(c)
        val folder=dir(c)
        require(folder.isDirectory||folder.mkdirs()) {"تعذر إنشاء مجلد العينة."}
        val name=UUID.randomUUID().toString()
        val webp=File(folder,"$name.webp").apply { writeBytes(bytes) }
        val ogg=sound?.let { File(folder,"$name.ogg").apply { writeBytes(it) } }
        prefs(c).edit().putString("sticker",webp.name).putString("audio",ogg?.name).apply()
        log(c,"Sample: WebP "+bytes.size+" bytes; sound-sha256="+(hash!=null)+"; matching Ogg="+(ogg!=null))
        return "تم تجهيز WebP. بصمة الصوت: "+(if(hash!=null)"موجودة" else "غير موجودة")+"؛ ملف صوت مطابق: "+(if(ogg!=null)"موجود" else "غير متاح")
    }
    fun handle(a: Activity,call: MethodCall,result: MethodChannel.Result): Boolean {
        try{
            when(call.method){
                "openImeSettings" -> { a.startActivity(Intent(Settings.ACTION_INPUT_METHOD_SETTINGS));result.success(null) }
                "showImePicker" -> { (a.getSystemService(Context.INPUT_METHOD_SERVICE) as InputMethodManager).showInputMethodPicker();result.success(null) }
                "probeReport" -> result.success(report(a))
                "clearProbe" -> {clear(a);result.success(null)}
                "prepareProbe" -> result.success(prepare(a,call.argument<String>("sticker")?:error("اختر ملصقاً."),call.argument<String>("audio")))
                else -> return false
            }
        }catch(e:Exception){result.error("PROBE",e.message,null)}
        return true
    }
}
