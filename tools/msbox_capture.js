'use strict';
/*
 * msbox_capture.js — 抓取 com.tayo.msbox 的登录协议
 *
 * 目标：该 App 的 __TEXT 是 FairPlay 加密的（cryptid=1），静态拿不到代码。
 * 运行时它一定会做三件事，只要把这三件事的输入输出记下来，就能还原协议：
 *   1. 用内嵌 RSA 公钥加密一段随机数 / AES 密钥  → SecKeyCreateEncryptedData
 *   2. 用 AES 加密请求体 / 解密响应体            → CCCrypt / CCCryptorUpdate
 *   3. 发登录请求                                → NSURLSession
 *
 * 用法（越狱设备 + frida-server）：
 *   frida -U -f com.tayo.msbox -l tools/msbox_capture.js --no-pause
 *   然后在 App 里正常登录一次，终端里会打印 URL / headers / body / RSA / AES 细节。
 *
 * 非越狱设备：用 Sideloadly 装一个带 frida-gadget 的重签名包，或改用
 * tools/ios_plugin 的 dylib 注入流程（思路相同：swizzle 下面这些函数）。
 */

function now() { return new Date().toISOString(); }
function log(tag, msg) { console.log('[' + now() + '][' + tag + '] ' + msg); }

function toHex(ptr, len) {
  if (ptr.isNull() || len <= 0) return '';
  try { return hexdump(ptr, { length: Math.min(len, 4096), ansi: false }); }
  catch (e) { return '<hexdump failed: ' + e + '>'; }
}

function bytesToHex(ptr, len) {
  if (ptr.isNull() || len <= 0) return '';
  var out = [];
  var n = Math.min(len, 4096);
  for (var i = 0; i < n; i++) {
    var b = ptr.add(i).readU8();
    out.push(('0' + b.toString(16)).slice(-2));
  }
  return out.join('');
}

function safeUtf8(ptr, len) {
  if (ptr.isNull() || len <= 0) return '';
  try { return ptr.readUtf8String(Math.min(len, 8192)); } catch (e) { return ''; }
}

/* ------------------------------------------------------------------ */
/* 1. RSA：SecKeyCreateEncryptedData / SecKeyCreateWithData            */
/* ------------------------------------------------------------------ */

var SecKeyCreateEncryptedData = Module.findExportByName(null, 'SecKeyCreateEncryptedData');
if (SecKeyCreateEncryptedData) {
  Interceptor.attach(SecKeyCreateEncryptedData, {
    onEnter: function (args) {
      this.plainPtr = args[2];
      this.plainLen = 0;
      try { this.plainLen = new ObjC.Object(args[2]).length(); } catch (e) {}
      log('RSA', 'SecKeyCreateEncryptedData plainLen=' + this.plainLen);
      if (this.plainLen > 0) log('RSA', 'plaintext(hex)=\n' + bytesToHex(this.plainPtr, this.plainLen));
    },
    onLeave: function (ret) {
      try {
        var data = new ObjC.Object(ret);
        var len = data.length();
        log('RSA', 'cipherLen=' + len + ' cipher(hex)=' + bytesToHex(data.bytes(), len));
      } catch (e) { log('RSA', 'onLeave err ' + e); }
    }
  });
} else {
  log('RSA', 'SecKeyCreateEncryptedData not found');
}

var SecKeyCreateWithData = Module.findExportByName(null, 'SecKeyCreateWithData');
if (SecKeyCreateWithData) {
  Interceptor.attach(SecKeyCreateWithData, {
    onEnter: function (args) {
      try {
        var data = new ObjC.Object(args[0]);
        var len = data.length();
        log('KEY', 'SecKeyCreateWithData len=' + len + ' hex=' + bytesToHex(data.bytes(), len));
        log('KEY', 'as utf8=' + safeUtf8(data.bytes(), len));
      } catch (e) { log('KEY', 'err ' + e); }
    }
  });
}

/* ------------------------------------------------------------------ */
/* 2. AES：CCCrypt / CCCryptorUpdate（CommonCrypto）                    */
/* ------------------------------------------------------------------ */

var CCCrypt = Module.findExportByName(null, 'CCCrypt');
if (CCCrypt) {
  Interceptor.attach(CCCrypt, {
    onEnter: function (args) {
      // CCCrypt(op, alg, options, key, keyLen, iv, dataIn, dataInLen, dataOut, dataOutLen, dataOutMoved)
      var op = args[0].toInt32();
      var alg = args[1].toInt32();
      var keyLen = args[4].toInt32();
      var inLen = args[7].toInt32();
      log('AES', 'CCCrypt op=' + op + ' alg=' + alg + ' keyLen=' + keyLen + ' inLen=' + inLen);
      log('AES', 'key(hex)=' + bytesToHex(args[3], keyLen));
      log('AES', 'iv(hex)=' + bytesToHex(args[5], 16));
      log('AES', 'in(hex)=' + bytesToHex(args[6], inLen));
      this.outPtr = args[8];
      this.movedPtr = args[10];
    },
    onLeave: function (ret) {
      try {
        var moved = this.movedPtr.readU32();
        log('AES', 'ret=' + ret + ' outLen=' + moved + ' out(hex)=' + bytesToHex(this.outPtr, moved));
      } catch (e) {}
    }
  });
} else {
  log('AES', 'CCCrypt not found');
}

var CCCryptorUpdate = Module.findExportByName(null, 'CCCryptorUpdate');
if (CCCryptorUpdate) {
  Interceptor.attach(CCCryptorUpdate, {
    onEnter: function (args) {
      var inLen = args[2].toInt32();
      log('AES', 'CCCryptorUpdate inLen=' + inLen + ' in(hex)=' + bytesToHex(args[1], inLen));
      this.outPtr = args[3];
      this.movedPtr = args[5];
    },
    onLeave: function (ret) {
      try {
        var moved = this.movedPtr.readU32();
        log('AES', 'CCCryptorUpdate outLen=' + moved + ' out(hex)=' + bytesToHex(this.outPtr, moved));
      } catch (e) {}
    }
  });
}

/* ------------------------------------------------------------------ */
/* 3. HTTP：NSURLSession 请求                                          */
/* ------------------------------------------------------------------ */

if (ObjC.available) {
  var methods = [
    ['NSURLSession', '- dataTaskWithRequest:completionHandler:'],
    ['NSURLSession', '- dataTaskWithRequest:'],
    ['NSURLSession', '- uploadTaskWithRequest:fromData:completionHandler:'],
    ['NSMutableURLRequest', '- setHTTPBody:']
  ];

  methods.forEach(function (pair) {
    var cls = ObjC.classes[pair[0]];
    if (!cls) return;
    var method = cls[pair[1]];
    if (!method) return;
    try {
      Interceptor.attach(method.implementation, {
        onEnter: function (args) {
          try {
            var req = null;
            if (pair[1].indexOf('setHTTPBody') >= 0) {
              // args[2] = NSData
              var body = new ObjC.Object(args[2]);
              var len = body.length();
              log('HTTP', 'setHTTPBody len=' + len);
              log('HTTP', 'body(utf8)=' + safeUtf8(body.bytes(), len));
              log('HTTP', 'body(hex)=' + bytesToHex(body.bytes(), len));
              return;
            }
            req = new ObjC.Object(args[2]);
            var url = req.URL().absoluteString().toString();
            var httpMethod = req.HTTPMethod();
            log('HTTP', 'URL=' + url + ' method=' + (httpMethod ? httpMethod.toString() : '?'));
            var headers = req.allHTTPHeaderFields();
            if (headers) log('HTTP', 'headers=' + headers.toString());
            var bodyData = req.HTTPBody();
            if (bodyData && !bodyData.isNull()) {
              var b = new ObjC.Object(bodyData);
              var blen = b.length();
              log('HTTP', 'bodyLen=' + blen);
              log('HTTP', 'body(utf8)=' + safeUtf8(b.bytes(), blen));
              log('HTTP', 'body(hex)=' + bytesToHex(b.bytes(), blen));
            }
          } catch (e) { log('HTTP', 'onEnter err ' + e); }
        }
      });
      log('HTTP', 'hooked ' + pair[0] + ' ' + pair[1]);
    } catch (e) {
      log('HTTP', 'hook failed ' + pair[1] + ' ' + e);
    }
  });

  // 响应：把 completionHandler 包一层，打印 status + body。
  try {
    var NSURLSession = ObjC.classes.NSURLSession;
    var m = NSURLSession['- dataTaskWithRequest:completionHandler:'];
    if (m) {
      var orig = m.implementation;
      var replacement = new NativeCallback(function (self, sel, request, block) {
        var wrapped = block;
        if (block && !block.isNull()) {
          try {
            var blockObj = new ObjC.Block(block);
            var origInvoke = blockObj.implementation;
            blockObj.implementation = function (data, response, error) {
              try {
                if (response && !response.isNull()) {
                  var r = new ObjC.Object(response);
                  log('HTTP', 'response status=' + r.statusCode() + ' url=' + r.URL().absoluteString());
                }
                if (data && !data.isNull()) {
                  var d = new ObjC.Object(data);
                  var len = d.length();
                  log('HTTP', 'response bodyLen=' + len + ' utf8=' + safeUtf8(d.bytes(), len));
                }
                if (error && !error.isNull()) log('HTTP', 'error=' + new ObjC.Object(error).toString());
              } catch (e) { log('HTTP', 'response err ' + e); }
              return origInvoke(data, response, error);
            };
            wrapped = blockObj;
          } catch (e) { log('HTTP', 'wrap block err ' + e); }
        }
        return orig(self, sel, request, wrapped);
      }, 'pointer', ['pointer', 'pointer', 'pointer', 'pointer']);
      Interceptor.replace(m.implementation, replacement);
      log('HTTP', 'response wrapper installed');
    }
  } catch (e) {
    log('HTTP', 'response wrapper failed ' + e);
  }
}

log('BOOT', 'msbox capture ready; 现在在 App 里登录一次');
