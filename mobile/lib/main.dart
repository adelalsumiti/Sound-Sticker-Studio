import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:file_picker/file_picker.dart';
import 'package:video_player/video_player.dart';
import 'package:http/http.dart' as http;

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
  final _host=TextEditingController(text:'http://127.0.0.1:8787');
  final _token=TextEditingController();
  VideoPlayerController? _video;
  File? _file;
  double _length=0,_start=0,_duration=5;
  bool _busy=false,_connected=false,_hideToken=true;
  String _status='اربط الخدمة المحلية ثم اختر فيديو.';
  static const _maxBytes=40*1024*1024;
  @override
  void dispose(){_host.dispose();_token.dispose();_video?.dispose();super.dispose();}
  void message(String s){if(mounted)setState(()=>_status=s);}
  Uri endpoint(String path,[Map<String,String>? query]){
    final base=Uri.tryParse(_host.text.trim());
    if(base==null||!['http','https'].contains(base.scheme)||base.host.isEmpty||base.userInfo.isNotEmpty||(base.path.isNotEmpty&&base.path!='/')||base.hasQuery||base.hasFragment){
      throw const FormatException('أدخل عنوان الخدمة فقط، مثل http://127.0.0.1:8787');
    }
    if(_token.text.trim().isEmpty)throw const FormatException('أدخل رمز الاتصال من الخدمة المحلية.');
    return base.replace(path:path,queryParameters:query);
  }
  Map<String,String> get headers=>{'Authorization':'Bearer ${_token.text.trim()}'};
  Map<String,dynamic> result(http.Response r){
    final data=jsonDecode(utf8.decode(r.bodyBytes));
    if(data is! Map<String,dynamic>)throw const FormatException('استجابة غير صالحة.');
    if(r.statusCode!=200)throw Exception(data['error']??'HTTP ${r.statusCode}');
    return data;
  }
  Future<void> check()async{
    setState(()=>_busy=true);
    try{
      final r=await http.get(endpoint('/status'),headers:headers).timeout(const Duration(seconds:8));
      final d=result(r);
      if(mounted)setState((){_connected=d['connected']==true;_status=_connected?'واتساب مرتبط بالخدمة.':'الخدمة متاحة؛ اربط واتساب أولاً.';});
    }catch(e){if(mounted)setState((){_connected=false;_status='تعذر الاتصال: $e';});}
    finally{if(mounted)setState(()=>_busy=false);}
  }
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
  Future<void> send()async{
    final file=_file;
    if(file==null)return;
    final proceed=await showDialog<bool>(context:context,builder:(ctx)=>Directionality(textDirection:TextDirection.rtl,child:AlertDialog(
      title:const Text('إرسال ملصق صوتي تجريبي'),
      content:const Text('سيُنقل الفيديو إلى خدمتك المحلية ويُرسل إلى محادثة نفسك عبر بروتوكول غير رسمي. لا يُضمن تشغيل الصوت أو عدم تقييد الحساب. هل تريد المتابعة؟'),
      actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('إلغاء')),FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('إرسال'))])));
    if(proceed!=true||!mounted)return;
    setState((){_busy=true;_status='جارٍ معالجة الفيديو...';});
    final client=http.Client();
    try{
      await _video?.pause();
      final uri=endpoint('/send',{'start':_start.toStringAsFixed(3),'duration':_duration.toStringAsFixed(3)});
      if(await file.length()>_maxBytes)throw Exception('الملف أكبر من الحد المسموح.');
      final request=http.Request('POST',uri)..headers.addAll({...headers,'Content-Type':'application/octet-stream'})..bodyBytes=await file.readAsBytes();
      final streamed=await client.send(request).timeout(const Duration(minutes:10));
      final response=await http.Response.fromStream(streamed).timeout(const Duration(seconds:20));
      message(result(response)['detail']?.toString()??'تحقق من محادثة نفسك في واتساب.');
    }catch(e){message('لم يتم تأكيد الإرسال: $e. افحص محادثة نفسك قبل إعادة المحاولة.');}
    finally{client.close();if(mounted)setState(()=>_busy=false);}
  }
  String sec(double n)=>'${n.toStringAsFixed(1)} ث';
  @override
  Widget build(BuildContext context){
    final v=_video;
    final maxStart=math.min(3600.0,math.max(0.0,_length-0.5));
    final maxDuration=math.min(5.0,math.max(0.5,_length-_start));
    return Scaffold(appBar:AppBar(title:const Text('Sound Sticker Studio'),centerTitle:true),
      body:SafeArea(child:Center(child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:680),child:ListView(padding:const EdgeInsets.all(16),children:[
        Text('ملصقات تتحرك وتتحدث',style:Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight:FontWeight.bold)),
        const SizedBox(height:6),const Text('نسخة تجريبية · الصوت الأصلي · تتطلب خدمة الربط المحلية'),
        const SizedBox(height:16),
        Card(child:Padding(padding:const EdgeInsets.all(16),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
          Row(children:[Icon(_connected?Icons.link:Icons.link_off,color:_connected?Colors.greenAccent:null),const SizedBox(width:8),const Expanded(child:Text('اتصال الخدمة المحلية'))]),
          const SizedBox(height:12),TextField(controller:_host,enabled:!_busy,textDirection:TextDirection.ltr,keyboardType:TextInputType.url,decoration:const InputDecoration(labelText:'عنوان الخدمة'),onChanged:(_)=>setState(()=>_connected=false)),
          const SizedBox(height:12),TextField(controller:_token,enabled:!_busy,obscureText:_hideToken,textDirection:TextDirection.ltr,enableSuggestions:false,autocorrect:false,decoration:InputDecoration(labelText:'رمز الاتصال',suffixIcon:IconButton(onPressed:()=>setState(()=>_hideToken=!_hideToken),icon:Icon(_hideToken?Icons.visibility:Icons.visibility_off))),onChanged:(_)=>setState(()=>_connected=false)),
          const SizedBox(height:10),OutlinedButton.icon(onPressed:_busy?null:check,icon:const Icon(Icons.sync),label:const Text('اختبار الاتصال')),
        ]))),
        Card(child:Padding(padding:const EdgeInsets.all(16),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
          if(v==null)const Padding(padding:EdgeInsets.symmetric(vertical:24),child:Column(children:[Icon(Icons.video_library_outlined,size:56),SizedBox(height:12),Text('اختر مقطع فيديو يحتوي على صوت')])),
          if(v!=null)...[
            Center(child:ConstrainedBox(constraints:const BoxConstraints(maxHeight:260,maxWidth:400),child:AspectRatio(aspectRatio:v.value.aspectRatio,child:VideoPlayer(v)))),
            ValueListenableBuilder<VideoPlayerValue>(valueListenable:v,builder:(context,value,_)=>Row(mainAxisAlignment:MainAxisAlignment.center,children:[IconButton(onPressed:_busy?null:()async{if(value.isPlaying){await v.pause();}else{await v.seekTo(Duration(milliseconds:(_start*1000).round()));await v.play();}},icon:Icon(value.isPlaying?Icons.pause_circle:Icons.play_circle),iconSize:40),Text('${sec(value.position.inMilliseconds/1000)} / ${sec(_length)}')])),
            Text('بداية المقطع: ${sec(_start)}'),Slider(value:_start,min:0,max:maxStart>0?maxStart:1,onChanged:!_busy&&maxStart>0?(value){setState((){_start=value;_duration=math.min(_duration,math.min(5.0,_length-value));});}:null,onChangeEnd:(value){v.pause();v.seekTo(Duration(milliseconds:(value*1000).round()));}),
            Text('مدة الملصق: ${sec(_duration)}'),Slider(value:_duration,min:0.5,max:maxDuration>0.5?maxDuration:1,onChanged:!_busy&&maxDuration>0.5?(value)=>setState(()=>_duration=value):null),
            const Row(children:[Icon(Icons.volume_up,color:Colors.greenAccent),SizedBox(width:8),Expanded(child:Text('الاحتفاظ بالصوت الأصلي مفعّل دائماً'))]),
          ],
          const SizedBox(height:12),OutlinedButton.icon(onPressed:_busy?null:pick,icon:const Icon(Icons.video_file),label:Text(v==null?'اختيار فيديو':'تغيير الفيديو')),
        ]))),
        const SizedBox(height:12),FilledButton.icon(onPressed:!_busy&&_connected&&_file!=null?send:null,icon:const Icon(Icons.send),label:const Padding(padding:EdgeInsets.symmetric(vertical:14),child:Text('إنشاء وإرسال ملصق صوتي'))),
        if(_busy)const Padding(padding:EdgeInsets.symmetric(vertical:12),child:LinearProgressIndicator()),
        Padding(padding:const EdgeInsets.all(12),child:SelectableText(_status)),
        const Text('بعد الإرسال افتح واتساب ← محادثة نفسك. تحقق من الصوت قبل إعادة التوجيه. هذه النسخة تحتاج خدمة الربط المحلية.',style:TextStyle(color:Colors.white60)),
      ])))));
  }
}
