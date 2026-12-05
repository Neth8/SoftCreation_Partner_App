import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

const apiUrl = String.fromEnvironment('SPGS_MOBILE_API', defaultValue: '');
const apiKey = String.fromEnvironment('SPGS_PUBLISHABLE_KEY', defaultValue: '');

class PartnerApi {
  final _storage = const FlutterSecureStorage();
  String? token;
  Map<String,dynamic>? user;
  List<Map<String, dynamic>> priceCategories = [];
  List<Map<String, dynamic>> devices = [];
  List<Map<String, dynamic>> supplies = [];
  Map<String, dynamic> pricing = {};

  Future<bool> restore() async {
    token = await _storage.read(key:'session');
    if(token == null) return false;
    try {
      final result = await call('me');
      user = Map<String,dynamic>.from(result['user']);
      if (result['priceCategories'] is List) {
        priceCategories = (result['priceCategories'] as List)
            .map((e) => Map<String, dynamic>.from(e as Map))
            .toList();
      }
      if (result['devices'] is List) {
        devices = (result['devices'] as List)
            .map((e) => Map<String, dynamic>.from(e as Map))
            .toList();
      }
      if (result['supplies'] is List) {
        supplies = (result['supplies'] as List)
            .map((e) => Map<String, dynamic>.from(e as Map))
            .toList();
      }
      if (result['pricing'] is Map) {
        pricing = Map<String, dynamic>.from(result['pricing'] as Map);
      }
      return true;
    }
    catch (_) {await logout();return false;}
  }
  Future<dynamic> call(String action, [Map<String,dynamic> body = const {}]) async {
    if(apiUrl.isEmpty || apiKey.isEmpty) throw Exception('Configure SPGS_MOBILE_API and SPGS_PUBLISHABLE_KEY using --dart-define.');
    final response=await http.post(Uri.parse(apiUrl), headers:{
      'Content-Type':'application/json','apikey':apiKey,
      if(token!=null) 'Authorization':'Bearer $token',
    },body:jsonEncode({'action':action,...body})).timeout(const Duration(seconds:25));
    dynamic data;
    try {data=jsonDecode(response.body);}catch (_) {throw Exception('Server response ${response.statusCode}');}
    if(response.statusCode>=400) throw Exception(data is Map?data['error']??'Request failed':'Request failed');
    return data;
  }
  Future<void> login(String username,String password,bool remember) async {
    final r=await call('login',{'username':username,'password':password,'remember':remember});
    token=r['token'] as String;
    user=Map<String,dynamic>.from(r['user']);
    if (r['priceCategories'] is List) {
      priceCategories = (r['priceCategories'] as List)
          .map((e) => Map<String, dynamic>.from(e as Map))
          .toList();
    }
    if (r['devices'] is List) {
      devices = (r['devices'] as List)
          .map((e) => Map<String, dynamic>.from(e as Map))
          .toList();
    }
    if (r['supplies'] is List) {
      supplies = (r['supplies'] as List)
          .map((e) => Map<String, dynamic>.from(e as Map))
          .toList();
    }
    if (r['pricing'] is Map) {
      pricing = Map<String, dynamic>.from(r['pricing'] as Map);
    }
    if(remember) {await _storage.write(key:'session',value:token);} else {await _storage.delete(key:'session');}
    await _storage.write(key:'remember',value:remember?'yes':'no');
    await _storage.write(key:'username',value:remember?username:'');
  }
  Future<String> rememberedUsername() async => await _storage.read(key:'username')??'';
  Future<void> logout() async {
    try {if(token!=null) await call('logout');}catch(_){ }
    token=null;user=null;
    priceCategories.clear();
    devices.clear();
    supplies.clear();
    pricing.clear();
    await _storage.delete(key:'session');
  }
}
