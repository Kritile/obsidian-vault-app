import 'dart:async';
import 'dart:io';
import 'package:dio/dio.dart';

import 'webdav_client.dart';

enum SyncRunOutcome {completed, stopped, failed}
enum SyncFailureKind {http, timeout, network, invalidResponse, conflict, certificate, other}

class SyncRunSummary {
  const SyncRunSummary({required this.startedAt,required this.elapsed,required this.outcome,
    this.downloaded=0,this.uploaded=0,this.deferred=0,this.conflicts=0,
    this.errorKind,this.httpStatus,this.method,this.depth});
  final DateTime startedAt;
  final Duration elapsed;
  final SyncRunOutcome outcome;
  final int downloaded,uploaded,deferred,conflicts;
  final SyncFailureKind? errorKind;
  final String? method,depth;
  final int? httpStatus;

  static const _methods={'PROPFIND','GET','PUT','DELETE','MOVE','MKCOL','HEAD','OPTIONS'};
  static String? _method(String? value)=>_methods.contains(value)?value:null;
  static String? _depth(String? value)=>value=='0'||value=='1'?value:null;
  static int? _status(int? value)=>value!=null&&value>=100&&value<=599?value:null;

  /// Classification only. Never retain exception.toString(), URI, headers,
  /// response data, filenames, account identifiers or request payloads.
  factory SyncRunSummary.failure(DateTime startedAt,Duration elapsed,Object error){
    SyncFailureKind kind=SyncFailureKind.other;
    int? status;
    String? method,depth;
    if(error is DioException){
      status=_status(error.response?.statusCode);
      method=_method(error.requestOptions.method.toUpperCase());
      for(final entry in error.requestOptions.headers.entries){
        if(entry.key.toLowerCase()=='depth'){
          depth=_depth(entry.value?.toString());
        }
      }
      kind=status!=null?SyncFailureKind.http:switch(error.type){
        DioExceptionType.connectionTimeout||DioExceptionType.sendTimeout||DioExceptionType.receiveTimeout=>SyncFailureKind.timeout,
        DioExceptionType.connectionError=>SyncFailureKind.network,
        DioExceptionType.badCertificate=>SyncFailureKind.certificate,
        _=>SyncFailureKind.other,
      };
    }else if(error is WebDavDirectoryReadException){
      final match=RegExp(r'^HTTP ([1-5]\d{2}) · PROPFIND · Depth: ([01])(?:\b|$)').firstMatch(error.message);
      if(match!=null){
        status=_status(int.tryParse(match[1]!));method='PROPFIND';depth=_depth(match[2]);kind=SyncFailureKind.http;
      }else{
        kind=SyncFailureKind.invalidResponse;
      }
    }else if(error is TimeoutException){kind=SyncFailureKind.timeout;}
    else if(error is SocketException){kind=SyncFailureKind.network;}
    else if(error is FormatException){kind=SyncFailureKind.invalidResponse;}
    else if(error is WebDavPreconditionFailed){kind=SyncFailureKind.conflict;}
    return SyncRunSummary(startedAt:startedAt,elapsed:elapsed,outcome:SyncRunOutcome.failed,
      errorKind:kind,httpStatus:status,method:method,depth:depth);
  }

  /// Localized, conditional advice. Deliberately separate from factual safeText.
  String? get suggestion {
    if(outcome!=SyncRunOutcome.failed)return null;
    final status=_status(httpStatus);
    if(status==401)return 'Проверьте полный логин и пароль приложения, если облако использует отдельный пароль для WebDAV.';
    if(status==403){
      if(_method(method)=='PROPFIND'&&_depth(depth)=='0'){
        return 'Отказ при проверке корневой папки. Проверьте конечный HTTPS-адрес, права на папку и пароль приложения.';
      }
      if(_method(method)=='PROPFIND'&&_depth(depth)=='1'){
        return 'Отказ при чтении списка файлов папки. Корень мог быть доступен; проверьте право читать содержимое и повторите проверку подключения.';
      }
      return 'Сервер отказал в доступе. Проверьте права на эту операцию и настройки подключения.';
    }
    if(status!=null&&status>=300&&status<400){
      return 'Сервер перенаправляет запрос. Укажите конечный HTTPS-адрес WebDAV явно; авторизация не передаётся по перенаправлению.';
    }
    if(status==405||status==501)return 'Сервер не поддерживает запрошенный метод. Проверьте, что указан именно адрес WebDAV.';
    if(status==409||status==412)return 'Сервер сообщает о конфликте версии. Проверьте очереди и сравните конфликтующие файлы.';
    if(status==429)return 'Сервер ограничил частоту запросов. Повторите позже; локальные изменения сохраняются.';
    if(status!=null&&status>=500)return 'Сбой на стороне сервера. Повторите позже; локальные данные не нужно удалять.';
    return switch(errorKind){
      SyncFailureKind.timeout=>'Сервер не ответил вовремя. Проверьте сеть и повторите подключение.',
      SyncFailureKind.network=>'Проверьте доступность сети и адрес сервера. Офлайн-изменения остаются локально.',
      SyncFailureKind.certificate=>'Проверьте сертификат сервера, HTTPS-адрес и дату устройства. Не обходите проверку сертификата.',
      SyncFailureKind.invalidResponse=>'Сервер прислал неожиданный ответ. Проверьте прямой адрес WebDAV, а не адрес веб-страницы.',
      SyncFailureKind.conflict=>'Сравните версии в разделе конфликтов перед перезаписью.',
      _=>'Скопируйте безопасную диагностику для проверки; пароль и содержимое заметок в неё не входят.',
    };
  }

  String get outcomeLabel=>switch(outcome){
    SyncRunOutcome.completed=>'Завершено',
    SyncRunOutcome.stopped=>'Остановлено',
    SyncRunOutcome.failed=>'Ошибка',
  };

  String get safeText {
    final status=_status(httpStatus),verb=_method(method),d=_depth(depth);
    final reason=switch(errorKind){
      SyncFailureKind.http=>'HTTP',
      SyncFailureKind.timeout=>'Тайм-аут',
      SyncFailureKind.network=>'Сетевое соединение',
      SyncFailureKind.invalidResponse=>'Некорректный ответ',
      SyncFailureKind.conflict=>'Конфликт версии',
      SyncFailureKind.certificate=>'Сертификат',
      SyncFailureKind.other=>'Другая ошибка',
      null=>'',
    };
    return [
      'Vellum · $outcomeLabel',
      'Начало (UTC): ${startedAt.toUtc().toIso8601String()}',
      'Длительность: ${elapsed.inMilliseconds} мс',
      if(outcome==SyncRunOutcome.failed)
        [if(status!=null)'HTTP $status' else if(reason.isNotEmpty)reason,
          ?verb,if(d!=null)'Depth: $d'].join(' · ')
      else
        'Загружено: $downloaded · отправлено: $uploaded · только в облаке: $deferred · конфликтов: $conflicts',
    ].join('\n');
  }
}
