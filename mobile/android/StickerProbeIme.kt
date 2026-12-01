package com.soundstickerstudio.sound_sticker_studio
import android.content.ClipDescription
import android.content.Context
import android.content.Intent
import android.inputmethodservice.InputMethodService
import android.os.Build
import android.os.Bundle
import android.view.View
import android.view.inputmethod.EditorInfo
import android.view.inputmethod.InputConnection
import android.view.inputmethod.InputContentInfo
import android.view.inputmethod.InputMethodManager
import android.widget.Button
import android.widget.LinearLayout
import android.widget.TextView

class StickerProbeIme : InputMethodService() {
    private var summary:TextView?=null
    private var normal:Button?=null
    private var sound:Button?=null
    private var lastEditor=""
    override fun onCreateInputView():View{
        val root=LinearLayout(this).apply { orientation=LinearLayout.VERTICAL;setPadding(16,12,16,12) }
        root.addView(TextView(this).apply { text="Sound Sticker Lab — لا تقرأ هذه اللوحة نصوص المحادثات." })
        summary=TextView(this).also { root.addView(it) }
        normal=Button(this).apply { text="اختبار WebP عادي";setOnClickListener { test(false) };root.addView(this) }
        sound=Button(this).apply { text="اختبار MIME الصوت المقترح";setOnClickListener { test(true) };root.addView(this) }
        root.addView(Button(this).apply {
            text="العودة إلى لوحة المفاتيح المعتادة"
            setOnClickListener { (getSystemService(Context.INPUT_METHOD_SERVICE) as InputMethodManager).showInputMethodPicker() }
        })
        refresh()
        return root
    }
    override fun onStartInputView(info:EditorInfo?,restarting:Boolean){
        super.onStartInputView(info,restarting);refresh()
    }
    override fun onFinishInputView(finishingInput:Boolean){
        lastEditor="";super.onFinishInputView(finishingInput)
    }
    private fun refresh(){
        val e=currentInputEditorInfo
        val pkg=e?.packageName
        val allowed=StickerProbe.target(pkg)&&Build.VERSION.SDK_INT>=25
        val types=if(allowed)e?.contentMimeTypes.orEmpty().toList() else emptyList()
        val supported=types.joinToString(", ").ifBlank{"(none)"}
        val ready=StickerProbe.sticker(this)!=null
        summary?.text=if(allowed)"WhatsApp MIME: $supported\nعينة جاهزة: $ready" else "افتح حقل الكتابة في واتساب. الاختبار معطّل هنا."
        normal?.isEnabled=allowed&&ready;sound?.isEnabled=allowed&&ready
        if(allowed){
            val signature="$pkg | $supported"
            if(signature!=lastEditor){StickerProbe.log(this,"Editor: $signature; Android API "+Build.VERSION.SDK_INT);lastEditor=signature}
        }
    }
    private fun test(isSound:Boolean){
        val e=currentInputEditorInfo?:return
        val pkg=e.packageName?:return
        if(!StickerProbe.target(pkg)||Build.VERSION.SDK_INT<25)return
        val conn=currentInputConnection?:return
        val file=StickerProbe.sticker(this)?:return
        val types=e.contentMimeTypes.orEmpty()
        val mime=if(isSound)StickerProbe.SOUND else if(types.any{ClipDescription.compareMimeTypes(StickerProbe.NORMAL,it)})StickerProbe.NORMAL else "image/webp"
        val advertised=types.any{ClipDescription.compareMimeTypes(mime,it)}
        val audio=if(isSound)StickerProbe.audio(this) else null
        val opts=Bundle()
        var audioUri:android.net.Uri?=null
        try{
            if(audio!=null){
                val u=StickerProbe.uri(this,audio)
                audioUri=u
                grantUriPermission(pkg,u,Intent.FLAG_GRANT_READ_URI_PERMISSION)
                opts.putParcelable("audioUri",u) // Hypothesis, not documented.
            }
            val info=InputContentInfo(StickerProbe.uri(this,file),ClipDescription("Sticker Lab",arrayOf(mime)),null)
            val accepted=conn.commitContent(info,InputConnection.INPUT_CONTENT_GRANT_READ_URI_PERMISSION,opts)
            StickerProbe.log(this,"commitContent mime=$mime advertised=$advertised audioExtra="+(audio!=null)+" returned=$accepted")
            summary?.text="MIME: $mime\nمعلن: $advertised | نتيجة الواجهة: $accepted\nتحقق يدوياً من وصول الملصق والصوت."
            audioUri?.let { u ->
                android.os.Handler(mainLooper).postDelayed({
                    runCatching { revokeUriPermission(pkg,u,Intent.FLAG_GRANT_READ_URI_PERMISSION) }
                },60000L)
            }
        }catch(e:Exception){
            audioUri?.let { runCatching { revokeUriPermission(pkg,it,Intent.FLAG_GRANT_READ_URI_PERMISSION) } }
            StickerProbe.log(this,"commitContent mime=$mime error="+e.javaClass.simpleName)
            summary?.text="فشل الاختبار: "+e.javaClass.simpleName
        }
    }
}
