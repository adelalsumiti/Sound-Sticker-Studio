import 'dart:io';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:file_picker/file_picker.dart';
import 'package:video_player/video_player.dart';
import 'package:flutter/services.dart';

void main() => runApp(const StudioApp());
class StudioApp extends StatelessWidget {
  const StudioApp({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
    debugShowCheckedModeBanner: false, title: 'Sound Sticker Studio',
    theme: ThemeData(useMaterial3:true,brightness:Brightness.dark,
      colorScheme:ColorScheme.fromSeed(seedColor:const Color(0xff25d366),brightness:Brightness.dark),
      scaffoldBackgroundColor:const Color(0xff101916),
      inputDecorationTheme:const InputDecorationTheme(border:OutlineInputBorder())),
    home:const Directionality(textDirection:TextDirection.rtl,child:StudioPage()));
}
class StudioPage extends StatefulWidget {
  const StudioPage({super.key});
  @override
  State<StudioPage> createState()=>_StudioPageState();
}
class _StudioPageState extends State<StudioPage>{
  static const _channel = MethodChannel('sound_sticker_studio/local_share');
  VideoPlayerController? _video;
  File? _file;
  double _length=0,_start=0,_duration=5;
  bool _busy=false;
  String _status='اختر فيديو وحدد المقطع للمشاركة.';
  static const _maxBytes=40*1024*1024;
  @override
  void dispose(){_video?.dispose();super.dispose();}
  void message(String s){if(mounted)setState(()=>_status=s);}
  Future<void> pick()async{
    setState(()=>_busy=true);
    VideoPlayerController? candidate;
    try{
      final picked=await FilePicker.platform.pickFiles(type:FileType.video,allowMultiple:false,withData:false);
      final path=picked?.files.single.path;
      if(path==null)return;
      final f=File(path);
      if(await f.length()>_maxBytes)throw Exception('اختر فيديو لا يزيد عن 40 MiB.');
      candidate=VideoPlayerController.file(f);
      await candidate.initialize().timeout(const Duration(seconds:15));
      final secs=candidate.value.duration.inMilliseconds/1000.0;
      if(secs<0.5)throw Exception('الفيديو أقصر من نصف ثانية.');
      if(!mounted)return;
      final old=_video;
      setState((){_video=candidate;_file=f;_length=secs;_start=0;_duration=math.min(5.0,secs);_status='حدد بداية المقطع ومدته.';});
      candidate=null;
      await old?.dispose();
    }catch(e){message('تعذر فتح الفيديو: $e');}
    finally{await candidate?.dispose();if(mounted)setState(()=>_busy=false);}
  }
  Future<void> send() async {
    final file = _file;
    if (file == null || _busy) return;
    setState(() { _busy = true; _status = 'جارٍ تجهيز الفيديو والصوت على هاتفك...'; });
    try {
      await _video?.pause();
      await _channel.invokeMethod<void>('shareClip', {
        'path': file.path,
        'startMs': (_start * 1000).round(),
        'endMs': ((_start + _duration) * 1000).round(),
      });
      message('تم فتح نافذة المشاركة. اختر التطبيق والمحادثة. المقطع فيديو MP4 وليس ملصق واتساب.');
    } on PlatformException catch (e) {
      message('تعذر تجهيز المقطع: ${e.message ?? e.code}');
    } catch (e) {
      message('تعذر فتح المشاركة: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }
  String sec(double n)=>'${n.toStringAsFixed(1)} ث';
  @override
  Widget build(BuildContext context){
    final v=_video;
    final maxStart=math.min(3600.0,math.max(0.0,_length-0.5));
    final maxDuration=math.min(5.0,math.max(0.5,_length-_start));
    return Scaffold(appBar:AppBar(title:const Text('Sound Sticker Studio'),centerTitle:true),
      body:SafeArea(child:Center(child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:680),child:ListView(padding:const EdgeInsets.all(16),children:[
        Text('مشاركة مقاطع قصيرة بالصوت',style:Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight:FontWeight.bold)),
        const SizedBox(height:6),const Text('معالجة محلية · لا حساب أو خادم · MP4'),
        const SizedBox(height:16),
        OutlinedButton.icon(onPressed: _busy ? null : () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const ProbePage())), icon: const Icon(Icons.science_outlined), label: const Text('مختبر الملصقات الصوتية V0.3.0')),

        const Card(child: Padding(padding: EdgeInsets.all(16), child: Text('تتم المشاركة كفيديو قصير بالصوت الأصلي، وليس كملصق واتساب صوتي. لا يدعم واتساب استيراد الملصق الصوتي عبر المشاركة العادية حالياً.'))),
        Card(child:Padding(padding:const EdgeInsets.all(16),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
          if(v==null)const Padding(padding:EdgeInsets.symmetric(vertical:24),child:Column(children:[Icon(Icons.video_library_outlined,size:56),SizedBox(height:12),Text('اختر مقطع فيديو يحتوي على صوت')])),
          if(v!=null)...[
            Center(child:ConstrainedBox(constraints:const BoxConstraints(maxHeight:260,maxWidth:400),child:AspectRatio(aspectRatio:v.value.aspectRatio,child:VideoPlayer(v)))),
            ValueListenableBuilder<VideoPlayerValue>(valueListenable:v,builder:(context,value,_)=>Row(mainAxisAlignment:MainAxisAlignment.center,children:[IconButton(onPressed:_busy?null:()async{if(value.isPlaying){await v.pause();}else{await v.seekTo(Duration(milliseconds:(_start*1000).round()));await v.play();}},icon:Icon(value.isPlaying?Icons.pause_circle:Icons.play_circle),iconSize:40),Text('${sec(value.position.inMilliseconds/1000)} / ${sec(_length)}')])),
            Text('بداية المقطع: ${sec(_start)}'),Slider(value:_start,min:0,max:maxStart>0?maxStart:1,onChanged:!_busy&&maxStart>0?(value){setState((){_start=value;_duration=math.min(_duration,math.min(5.0,_length-value));});}:null,onChangeEnd:(value){v.pause();v.seekTo(Duration(milliseconds:(value*1000).round()));}),
            Text('مدة المقطع: ${sec(_duration)}'),Slider(value:_duration,min:0.5,max:maxDuration>0.5?maxDuration:1,onChanged:!_busy&&maxDuration>0.5?(value)=>setState(()=>_duration=value):null),
            const Row(children:[Icon(Icons.volume_up,color:Colors.greenAccent),SizedBox(width:8),Expanded(child:Text('الاحتفاظ بالصوت الأصلي إذا كان الفيديو يحتوي عليه'))]),
          ],
          const SizedBox(height:12),OutlinedButton.icon(onPressed:_busy?null:pick,icon:const Icon(Icons.video_file),label:Text(v==null?'اختيار فيديو':'تغيير الفيديو')),
        ]))),
        const SizedBox(height:12),FilledButton.icon(onPressed:!_busy&&_file!=null?send:null,icon:const Icon(Icons.share),label:const Padding(padding:EdgeInsets.symmetric(vertical:14),child:Text('مشاركة المقطع بالصوت'))),
        if(_busy)const Padding(padding:EdgeInsets.symmetric(vertical:12),child:LinearProgressIndicator()),
        Padding(padding:const EdgeInsets.all(12),child:SelectableText(_status)),
        const Text('اختر واتساب أو تيليجرام أو أي تطبيق يدعم استقبال الفيديو من نافذة المشاركة. لا حاجة إلى الاقتران.',style:TextStyle(color:Colors.white60)),
      ])))));
  }
}


class ProbePage extends StatefulWidget {
  const ProbePage({super.key});
  @override
  State<ProbePage> createState() => _ProbePageState();
}
class _ProbePageState extends State<ProbePage> {
  static const channel = MethodChannel('sound_sticker_studio/local_share');
  String? sticker, audio;
  String report = 'لا توجد نتائج بعد.', status = 'اختر ملف WebP الأصلي.';
  bool busy = false;
  Future<void> action(String method) async {
    try { await channel.invokeMethod<void>(method); }
    catch (e) { if(mounted) setState(()=>status='$e'); }
  }
  Future<void> pick(bool sound) async {
    try {
      final r=await FilePicker.platform.pickFiles(type:FileType.any,allowMultiple:false);
      final p=r?.files.single.path;
      if(p!=null&&mounted)setState((){if(sound){audio=p;}else{sticker=p;}});
    } catch(e){if(mounted)setState(()=>status='$e');}
  }
  Future<void> prepare() async {
    if(sticker==null||busy)return;
    setState(()=>busy=true);
    try{
      final r=await channel.invokeMethod<String>('prepareProbe',{'sticker':sticker,'audio':audio});
      if(mounted)setState(()=>status=r??'تم تجهيز العينة.');
      await refresh();
    }catch(e){if(mounted)setState(()=>status='$e');}
    finally{if(mounted)setState(()=>busy=false);}
  }
  Future<void> refresh()async{
    try{final r=await channel.invokeMethod<String>('probeReport');if(mounted)setState(()=>report=r??'');}
    catch(e){if(mounted)setState(()=>report='$e');}
  }
  @override
  void initState(){super.initState();refresh();}
  @override
  Widget build(BuildContext context)=>Directionality(textDirection:TextDirection.rtl,child:Scaffold(
    appBar:AppBar(title:const Text('مختبر الملصقات الصوتية')),
    body:SafeArea(child:ListView(padding:const EdgeInsets.all(16),children:[
      const Text('اختبار تشخيصي وليس منشئ ملصقات صوتية مضموناً. لا يقرأ نصوص المحادثات ولا يرسل تلقائياً ولا يحتاج حساباً أو خادماً.'),
      const SizedBox(height:16),
      OutlinedButton(onPressed:busy?null:()=>pick(false),child:const Text('1. اختيار ملف WebP')),
      if(sticker!=null)Text(sticker!.split('/').last),
      OutlinedButton(onPressed:busy?null:()=>pick(true),child:const Text('اختيار Ogg/Opus مطابق (اختياري)')),
      if(audio!=null)Row(children:[Expanded(child:Text(audio!.split('/').last)),IconButton(onPressed:busy?null:()=>setState(()=>audio=null),icon:const Icon(Icons.close))]),
      FilledButton(onPressed:busy||sticker==null?null:prepare,child:const Text('2. تجهيز العينة')),
      SelectableText(status),
      const Divider(height:28),
      OutlinedButton(onPressed:()=>action('openImeSettings'),child:const Text('3. تفعيل لوحة Sound Sticker Lab')),
      const Text('افتح محادثة نفسك في واتساب واضغط حقل الكتابة، ثم بدّل لوحة المفاتيح إلى Sound Sticker Lab. اختبر WebP العادي ثم MIME الصوت المقترح. تحقق يدوياً من وصول الملصق والصوت.'),
      OutlinedButton(onPressed:()=>action('showImePicker'),child:const Text('محدد لوحة المفاتيح')),
      const Divider(height:28),
      FilledButton.tonal(onPressed:refresh,child:const Text('4. تحديث التقرير')),
      OutlinedButton.icon(onPressed:()=>Clipboard.setData(ClipboardData(text:report)),icon:const Icon(Icons.copy),label:const Text('نسخ التقرير')),
      OutlinedButton(onPressed:()async{await action('clearProbe');await refresh();},child:const Text('مسح العينة والتقرير')),
      Directionality(textDirection:TextDirection.ltr,child:SelectableText(report)),
    ]))));
}
