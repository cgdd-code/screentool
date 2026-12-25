(() => {
  var __defProp = Object.defineProperty;
  var __getOwnPropNames = Object.getOwnPropertyNames;
  var __defNormalProp = (obj, key, value) => key in obj ? __defProp(obj, key, { enumerable: true, configurable: true, writable: true, value }) : obj[key] = value;
  var __esm = (fn, res, err) => function __init() {
    if (err) throw err[0];
    try {
      return fn && (res = (0, fn[__getOwnPropNames(fn)[0]])(fn = 0)), res;
    } catch (e) {
      throw err = [e], e;
    }
  };
  var __commonJS = (cb, mod) => function __require() {
    try {
      return mod || (0, cb[__getOwnPropNames(cb)[0]])((mod = { exports: {} }).exports, mod), mod.exports;
    } catch (e) {
      throw mod = 0, e;
    }
  };
  var __publicField = (obj, key, value) => __defNormalProp(obj, typeof key !== "symbol" ? key + "" : key, value);

  // node_modules/@noble/hashes/utils.js
  function isBytes(a) {
    return a instanceof Uint8Array || ArrayBuffer.isView(a) && a.constructor.name === "Uint8Array" && "BYTES_PER_ELEMENT" in a && a.BYTES_PER_ELEMENT === 1;
  }
  function anumber(n, title = "") {
    if (typeof n !== "number")
      throw new TypeError(atitle(title) + "expected number, got " + typeof n);
    if (!Number.isSafeInteger(n) || n < 0)
      throw new RangeError(atitle(title) + "expected integer >= 0, got " + n);
    return n;
  }
  function _checkOutputLength(length, title = "outputLen") {
    anumber(length, title);
    if (length >= 2 ** 29)
      throw new RangeError(atitle(title) + "expected fewer than 2^29 bytes");
    return length;
  }
  function abool(value, title = "") {
    if (typeof value !== "boolean")
      throw new TypeError(atitle(title) + "expected boolean, got type=" + typeof value);
    return value;
  }
  function abytes(value, length, title = "") {
    if (isBytes(value) && (length === void 0 || value.length === length))
      return value;
    if (length !== void 0)
      anumber(length, "length");
    const bytes = isBytes(value);
    const ofLen = length !== void 0 ? ` of length ${length}` : "";
    const got = bytes ? `length=${value.length}` : `type=${typeof value}`;
    const message = atitle(title) + "expected Uint8Array" + ofLen + ", got " + got;
    if (!bytes)
      throw new TypeError(message);
    throw new RangeError(message);
  }
  function copyBytes(bytes) {
    return Uint8Array.from(abytes(bytes));
  }
  function ahash(h) {
    if (typeof h !== "function" || typeof h.create !== "function")
      throw new TypeError("expected hash wrapped by utils.createHasher");
    if (Object.prototype.hasOwnProperty.call(h, "tupleMode") && h.tupleMode)
      throw new TypeError("expected a byte-stream hash");
    anumber(h.outputLen);
    anumber(h.blockLen);
    if (h.outputLen < 1 || h.blockLen < 1)
      throw new Error("hash blockLen / outputLen must be >= 1");
  }
  function aexists(instance, checkFinished = true) {
    if (checkFinished !== true && checkFinished !== false)
      throw new TypeError('"checkFinished" expected boolean, got type=' + typeof checkFinished);
    if (instance.destroyed)
      throw new Error("hash was destroyed");
    if (checkFinished && instance.finished)
      throw new Error("digest() was already called");
  }
  function aoutput(out, instance) {
    abytes(out, void 0, "output");
    const min = instance.outputLen;
    if (!(out.length >= min)) {
      throw new RangeError('"output" expected length >= ' + min);
    }
  }
  function _i32(arr) {
    return new Int32Array(arr.buffer, arr.byteOffset, Math.floor(arr.byteLength / 4));
  }
  function clean(...arrays) {
    for (let i = 0; i < arrays.length; i++) {
      arrays[i].fill(0);
    }
  }
  function createView(arr) {
    return new DataView(arr.buffer, arr.byteOffset, arr.byteLength);
  }
  function byteSwap(word) {
    return word << 24 & 4278190080 | word << 8 & 16711680 | word >>> 8 & 65280 | word >>> 24 & 255;
  }
  function byteSwap32(arr) {
    for (let i = 0; i < arr.length; i++) {
      arr[i] = byteSwap(arr[i]);
    }
    return arr;
  }
  function nextTick(onReject) {
    const host = globalThis;
    if (typeof host.scheduler?.yield === "function") {
      const promise = host.scheduler.yield();
      if (onReject)
        promise.catch(onReject);
      return promise;
    }
    return new Promise((resolve) => host.setTimeout(resolve, 0));
  }
  async function asyncLoop(iters, tick, cb, onReject) {
    anumber(iters, "iters");
    anumber(tick, "tick");
    if (typeof cb !== "function")
      throw new TypeError("callback must be a function");
    let ts = Date.now();
    for (let i = 0; i < iters; i++) {
      cb(i);
      const diff = Date.now() - ts;
      if (diff >= 0 && diff < tick)
        continue;
      await nextTick(onReject);
      ts = Date.now();
    }
  }
  function utf8ToBytes(str) {
    if (typeof str !== "string")
      throw new TypeError("string expected");
    const encoded = new TextEncoder().encode(str);
    try {
      return new Uint8Array(encoded);
    } finally {
      clean(encoded);
    }
  }
  function kdfInputToBytes(data, errorTitle = "") {
    if (typeof data === "string")
      return utf8ToBytes(data);
    return abytes(data, void 0, errorTitle);
  }
  function checkOpts(defaults, opts, title = "opts", keys = []) {
    aopts(defaults, "defaults");
    if (opts !== void 0)
      aopts(opts, title);
    const merged = Object.assign(/* @__PURE__ */ Object.create(null), defaults, opts);
    if (opts === void 0)
      return merged;
    const proto = Object.getPrototypeOf(opts);
    if ((proto === Object.prototype || proto === null) && Object.getOwnPropertyNames(opts).length === Object.keys(opts).length)
      return merged;
    for (const k of keys.concat(Object.keys(defaults))) {
      if (hasOwn(opts, k)) {
        if (!Object.prototype.propertyIsEnumerable.call(opts, k))
          merged[k] = opts[k];
      } else if (k in opts) {
        for (let p = proto; p !== null; p = Object.getPrototypeOf(p)) {
          if (!hasOwn(p, k))
            continue;
          if (p === Object.prototype)
            break;
          throw new TypeError(`"${k}" option must be an own property`);
        }
      }
    }
    return merged;
  }
  function _hashOnce(hash, message) {
    try {
      _checkOutputLength(hash.outputLen);
      return hash.update(message).digest();
    } catch (error) {
      hash.destroy();
      throw error;
    }
  }
  function _digestOutput(hash) {
    let out;
    try {
      out = new Uint8Array(_checkOutputLength(hash.outputLen));
      hash.digestInto(out);
      return out;
    } catch (error) {
      if (out)
        clean(out);
      hash.destroy();
      throw error;
    }
  }
  function _initHasher(hashC, hashCons, info) {
    const tmp = hashCons(void 0);
    hashC.outputLen = tmp.outputLen;
    hashC.blockLen = tmp.blockLen;
    hashC.canXOF = tmp.canXOF;
    hashC.create = (opts) => hashCons(opts);
    if (info)
      Object.assign(hashC, info);
    return Object.freeze(hashC);
  }
  function _createHasher(hashCons, info) {
    const hashC = (msg, opts) => {
      const h = hashCons(opts);
      try {
        return h.update(msg).digest();
      } catch (error) {
        h.destroy();
        throw error;
      }
    };
    return _initHasher(hashC, hashCons, info);
  }
  var atitle, hasOwn, aobject, aopts, isLE, swap32IfBE;
  var init_utils = __esm({
    "node_modules/@noble/hashes/utils.js"() {
      atitle = (title) => title ? `"${title}" ` : "";
      hasOwn = (o, k) => Object.prototype.hasOwnProperty.call(o, k);
      aobject = (value, label) => {
        if (value === null || typeof value !== "object" || Array.isArray(value) || Object.prototype.toString.call(value) !== "[object Object]")
          throw new TypeError(atitle(label === "object" ? "" : label) + "expected object, got type=" + typeof value);
      };
      aopts = (value, label) => {
        aobject(value, label);
        if (ArrayBuffer.isView(value))
          throw new TypeError(`"${label}" expected object, got ArrayBuffer view`);
        if (hasOwn(value, "__proto__"))
          throw new TypeError(`"${label}.__proto__" is not allowed`);
      };
      isLE = /* @__PURE__ */ (() => new Uint8Array(new Uint32Array([287454020]).buffer)[0] === 68)();
      swap32IfBE = isLE ? (u) => u : byteSwap32;
    }
  });

  // node_modules/@noble/hashes/hmac.js
  var _HMAC, hmac;
  var init_hmac = __esm({
    "node_modules/@noble/hashes/hmac.js"() {
      init_utils();
      _HMAC = class {
        constructor(hash, key) {
          __publicField(this, "oHash");
          __publicField(this, "iHash");
          __publicField(this, "blockLen");
          __publicField(this, "outputLen");
          __publicField(this, "canXOF", false);
          __publicField(this, "finished", false);
          __publicField(this, "destroyed", false);
          ahash(hash);
          abytes(key, void 0, "key");
          this.iHash = hash.create();
          if (typeof this.iHash.update !== "function")
            throw new Error("expected Hash instance");
          this.blockLen = this.iHash.blockLen;
          this.outputLen = this.iHash.outputLen;
          const blockLen = this.blockLen;
          const pad = new Uint8Array(blockLen);
          let hashedKey;
          let oHash;
          try {
            if (key.length > blockLen) {
              const keyHash = hash.create();
              try {
                hashedKey = new Uint8Array(_checkOutputLength(keyHash.outputLen));
                keyHash.update(key).digestInto(hashedKey);
              } finally {
                keyHash.destroy();
              }
            }
            pad.set(hashedKey ?? key);
            for (let i = 0; i < pad.length; i++)
              pad[i] ^= 54;
            this.iHash.update(pad);
            this.oHash = oHash = hash.create();
            for (let i = 0; i < pad.length; i++)
              pad[i] ^= 54 ^ 92;
            oHash.update(pad);
          } catch (error) {
            this.iHash.destroy();
            oHash?.destroy();
            throw error;
          } finally {
            clean(pad);
            if (hashedKey)
              clean(hashedKey);
          }
        }
        update(buf) {
          aexists(this);
          this.iHash.update(buf);
          return this;
        }
        digestInto(out) {
          aexists(this);
          aoutput(out, this);
          this.finished = true;
          const buf = out.subarray(0, this.outputLen);
          this.iHash.digestInto(buf);
          this.oHash.update(buf);
          this.oHash.digestInto(buf);
          this.destroy();
        }
        digest() {
          aexists(this);
          return _digestOutput(this);
        }
        _cloneInto(to) {
          const existing = to;
          to || (to = Object.create(Object.getPrototypeOf(this), {}));
          const { oHash, iHash, finished, destroyed, blockLen, outputLen, canXOF } = this;
          to = to;
          to.finished = finished;
          to.destroyed = destroyed;
          to.blockLen = blockLen;
          to.outputLen = outputLen;
          to.canXOF = canXOF;
          to.oHash = oHash._cloneInto(existing?.oHash);
          to.iHash = iHash._cloneInto(existing?.iHash);
          return to;
        }
        clone() {
          return this._cloneInto();
        }
        destroy() {
          this.destroyed = true;
          this.oHash.destroy();
          this.iHash.destroy();
        }
      };
      hmac = /* @__PURE__ */ (() => {
        const hmac_ = ((hash, key, message) => _hashOnce(new _HMAC(hash, key), message));
        hmac_.create = (hash, key) => new _HMAC(hash, key);
        return hmac_;
      })();
    }
  });

  // node_modules/@noble/hashes/_u64.js
  function setU64FromNum(view, byteOffset, n, isLE2) {
    const h = fromNumH(n);
    const l = fromNumL(n);
    view.setUint32(byteOffset, isLE2 ? l : h, isLE2);
    view.setUint32(byteOffset + 4, isLE2 ? h : l, isLE2);
  }
  var fromNumH, fromNumL;
  var init_u64 = __esm({
    "node_modules/@noble/hashes/_u64.js"() {
      fromNumH = (n) => n / 2 ** 32 | 0;
      fromNumL = (n) => n >>> 0;
    }
  });

  // node_modules/@noble/hashes/_md.js
  function _primeRoots(out, fn, check) {
    let h = 0;
    for (let p = 2, i = 0; i < out.length; p++) {
      let d = 2;
      while (p % d)
        d++;
      if (d === p) {
        const w = fn(p) % 1 * 2 ** 32 | 0;
        out[i++] = w;
        h = (h << 5) - h + w | 0;
      }
    }
    if (h !== check)
      throw new Error("invalid SHA2 constants");
    return out;
  }
  var HashMD, SHA256_IV;
  var init_md = __esm({
    "node_modules/@noble/hashes/_md.js"() {
      init_u64();
      init_utils();
      HashMD = class {
        constructor(blockLen, outputLen, padOffset, isLE2) {
          __publicField(this, "blockLen");
          __publicField(this, "outputLen");
          __publicField(this, "canXOF", false);
          __publicField(this, "padOffset");
          __publicField(this, "isLE");
          // For partial updates less than block size
          __publicField(this, "buffer");
          __publicField(this, "view");
          __publicField(this, "finished", false);
          __publicField(this, "length", 0);
          __publicField(this, "pos", 0);
          __publicField(this, "destroyed", false);
          anumber(blockLen, "blockLen");
          anumber(outputLen, "outputLen");
          anumber(padOffset, "padOffset");
          abool(isLE2, "isLE");
          this.blockLen = blockLen;
          this.outputLen = outputLen;
          this.padOffset = padOffset;
          this.isLE = isLE2;
          this.buffer = new Uint8Array(blockLen);
          this.view = createView(this.buffer);
        }
        update(data) {
          aexists(this);
          abytes(data);
          const { view, buffer, blockLen } = this;
          const len = data.length;
          let processed = false;
          for (let pos = 0; pos < len; ) {
            const take = Math.min(blockLen - this.pos, len - pos);
            if (take === blockLen) {
              if (len - pos < 2 * blockLen && data.byteLength - pos >= blockLen) {
                buffer.set(len === blockLen ? data : data.subarray(pos, pos + blockLen));
                this.process(view, 0);
                buffer.fill(0);
                pos += blockLen;
                processed = true;
                continue;
              }
              const dataView = createView(data);
              for (; blockLen <= len - pos; pos += blockLen)
                this.process(dataView, pos);
              processed = true;
              continue;
            }
            buffer.set(pos === 0 && take === len ? data : data.subarray(pos, pos + take), this.pos);
            this.pos += take;
            pos += take;
            if (this.pos === blockLen) {
              this.process(view, 0);
              this.pos = 0;
              processed = true;
            }
          }
          this.length += data.length;
          if (processed)
            this.roundClean();
          return this;
        }
        digestInto(out) {
          aexists(this);
          aoutput(out, this);
          this.finished = true;
          const { buffer, view, blockLen, isLE: isLE2 } = this;
          let { pos } = this;
          buffer[pos++] = 128;
          buffer.fill(0, pos);
          if (this.padOffset > blockLen - pos) {
            this.process(view, 0);
            buffer.fill(0);
          }
          setU64FromNum(view, blockLen - 8, this.length * 8, isLE2);
          this.process(view, 0);
          this.roundClean();
          const len = this.outputLen;
          const outLen = len / 4;
          const state = this.get();
          if (len % 4 || outLen > state.length)
            throw new Error("invalid outputLen");
          for (let i = 0, p = 0; i < outLen; i++, p += 4) {
            const w = state[i];
            if (isLE2) {
              out[p] = w;
              out[p + 1] = w >>> 8;
              out[p + 2] = w >>> 16;
              out[p + 3] = w >>> 24;
            } else {
              out[p] = w >>> 24;
              out[p + 1] = w >>> 16;
              out[p + 2] = w >>> 8;
              out[p + 3] = w;
            }
          }
        }
        digest() {
          const { buffer, outputLen } = this;
          this.digestInto(buffer);
          const res = buffer.slice(0, outputLen);
          this.destroy();
          return res;
        }
        _cloneIntoMeta(to) {
          const { buffer, length, finished, destroyed, pos } = this;
          to.destroyed = destroyed;
          to.finished = finished;
          to.length = length;
          to.pos = pos;
          if (pos)
            to.buffer.set(buffer);
          return to;
        }
        clone() {
          return this._cloneInto();
        }
      };
      SHA256_IV = /* @__PURE__ */ _primeRoots(
        /* @__PURE__ */ new Uint32Array(8),
        Math.sqrt,
        -1516613119
      );
    }
  });

  // node_modules/@noble/hashes/sha2.js
  function sha256Compress(S, W) {
    let A = S[0], B = S[1], C = S[2], D = S[3], E = S[4], F = S[5], G = S[6], H = S[7];
    let T1 = 0, T2 = 0;
    for (let i = 0; i < 64; i += 2) {
      const j = i & 15;
      let w0 = W[j];
      if (i >= 16) {
        const W15 = W[j + 1 & 15], W2 = W[j + 14 & 15];
        w0 = (w0 + ((W15 >>> 7 | W15 << 25) ^ (W15 >>> 18 | W15 << 14) ^ W15 >>> 3) | 0) + (W[j + 9 & 15] + ((W2 >>> 17 | W2 << 15) ^ (W2 >>> 19 | W2 << 13) ^ W2 >>> 10) | 0) | 0;
        W[j] = w0;
      }
      T1 = ((H + SHA256_K[i] | 0) + w0 | 0) + (G ^ E & (F ^ G)) | 0;
      T1 = T1 + ((E >>> 6 | E << 26) ^ (E >>> 11 | E << 21) ^ (E >>> 25 | E << 7)) | 0;
      T2 = ((A >>> 2 | A << 30) ^ (A >>> 13 | A << 19) ^ (A >>> 22 | A << 10)) + (A & B ^ C & (A ^ B)) | 0;
      H = G;
      G = F;
      F = E;
      E = D + T1 | 0;
      D = C;
      C = B;
      B = A;
      A = T1 + T2 | 0;
      const j1 = i + 1 & 15;
      let w1 = W[j1];
      if (i >= 16) {
        const W15 = W[j1 + 1 & 15], W2 = W[j1 + 14 & 15];
        w1 = (w1 + ((W15 >>> 7 | W15 << 25) ^ (W15 >>> 18 | W15 << 14) ^ W15 >>> 3) | 0) + (W[j1 + 9 & 15] + ((W2 >>> 17 | W2 << 15) ^ (W2 >>> 19 | W2 << 13) ^ W2 >>> 10) | 0) | 0;
        W[j1] = w1;
      }
      T1 = ((H + SHA256_K[i + 1] | 0) + w1 | 0) + (G ^ E & (F ^ G)) | 0;
      T1 = T1 + ((E >>> 6 | E << 26) ^ (E >>> 11 | E << 21) ^ (E >>> 25 | E << 7)) | 0;
      T2 = ((A >>> 2 | A << 30) ^ (A >>> 13 | A << 19) ^ (A >>> 22 | A << 10)) + (A & B ^ C & (A ^ B)) | 0;
      H = G;
      G = F;
      F = E;
      E = D + T1 | 0;
      D = C;
      C = B;
      B = A;
      A = T1 + T2 | 0;
    }
    S[0] = A + S[0] | 0;
    S[1] = B + S[1] | 0;
    S[2] = C + S[2] | 0;
    S[3] = D + S[3] | 0;
    S[4] = E + S[4] | 0;
    S[5] = F + S[5] | 0;
    S[6] = G + S[6] | 0;
    S[7] = H + S[7] | 0;
  }
  var SHA256_K, SHA256_W, SHA2_32B, _SHA256;
  var init_sha2 = __esm({
    "node_modules/@noble/hashes/sha2.js"() {
      init_md();
      SHA256_K = /* @__PURE__ */ _primeRoots(
        /* @__PURE__ */ new Int32Array(64),
        Math.cbrt,
        -366505483
      );
      SHA256_W = /* @__PURE__ */ new Int32Array(/* @__PURE__ */ new ArrayBuffer(64));
      SHA2_32B = class extends HashMD {
        constructor(outputLen, IV) {
          super(64, outputLen, 8, false);
          // Chaining value in one Int32Array(8), updated in place by the shared sha256Compress().
          __publicField(this, "S");
          const S = new Int32Array(8);
          S.set(IV);
          this.S = S;
        }
        get() {
          return this.S;
        }
        _cloneInto(to) {
          (to || (to = new this.constructor())).S.set(this.S);
          return this._cloneIntoMeta(to);
        }
        process(view, offset) {
          for (let i = 0; i < 16; i++, offset += 4)
            SHA256_W[i] = view.getInt32(offset, false);
          sha256Compress(this.S, SHA256_W);
        }
        roundClean() {
          for (let i = 0; i < 16; i++)
            SHA256_W[i] = 0;
        }
        destroy() {
          this.destroyed = true;
          this.buffer.fill(0);
          for (let i = 0; i < 8; i++)
            this.S[i] = 0;
        }
      };
      _SHA256 = class extends SHA2_32B {
        constructor() {
          super(32, SHA256_IV);
        }
      };
    }
  });

  // node_modules/@noble/hashes/scrypt.js
  function scryptPbkdf2(password, salt, dkLen, out) {
    const p = kdfInputToBytes(password, "password");
    try {
      const s = kdfInputToBytes(salt, "salt");
      try {
        const DK = out ?? new Uint8Array(dkLen);
        const { iHash, oHash, outputLen } = hmac.create(scryptSha256, p);
        const u = new Uint8Array(outputLen);
        const counter = new Uint8Array(4);
        const view = createView(counter);
        const salted = iHash._cloneInto().update(s);
        const work = oHash._cloneInto();
        void iHash._cloneInto;
        void oHash._cloneInto;
        for (let ti = 1, pos = 0; pos < dkLen; ti++, pos += outputLen) {
          const Ti = DK.subarray(pos, pos + outputLen);
          view.setInt32(0, ti, false);
          salted._cloneInto(work).update(counter).digestInto(u);
          oHash._cloneInto(work).update(u).digestInto(u);
          Ti.set(u.subarray(0, Ti.length));
        }
        iHash.destroy();
        oHash.destroy();
        salted.destroy();
        work.destroy();
        clean(u);
        return DK;
      } finally {
        if (typeof salt === "string")
          clean(s);
      }
    } finally {
      if (typeof password === "string")
        clean(p);
    }
  }
  function BlockMix(input, ii, out, oi, r) {
    let head = oi;
    let tail = oi + 16 * r;
    const si = ii + (2 * r - 1) * 16;
    let s00 = input[si], s01 = input[si + 1];
    let s02 = input[si + 2], s03 = input[si + 3];
    let s04 = input[si + 4], s05 = input[si + 5];
    let s06 = input[si + 6], s07 = input[si + 7];
    let s08 = input[si + 8], s09 = input[si + 9];
    let s10 = input[si + 10], s11 = input[si + 11];
    let s12 = input[si + 12], s13 = input[si + 13];
    let s14 = input[si + 14], s15 = input[si + 15];
    for (let block = 0; block < 2 * r; block++) {
      s00 ^= input[ii];
      s01 ^= input[ii + 1];
      s02 ^= input[ii + 2];
      s03 ^= input[ii + 3];
      s04 ^= input[ii + 4];
      s05 ^= input[ii + 5];
      s06 ^= input[ii + 6];
      s07 ^= input[ii + 7];
      s08 ^= input[ii + 8];
      s09 ^= input[ii + 9];
      s10 ^= input[ii + 10];
      s11 ^= input[ii + 11];
      s12 ^= input[ii + 12];
      s13 ^= input[ii + 13];
      s14 ^= input[ii + 14];
      s15 ^= input[ii + 15];
      ii += 16;
      let x00 = s00, x01 = s01, x02 = s02, x03 = s03, x04 = s04, x05 = s05, x06 = s06, x07 = s07, x08 = s08, x09 = s09, x10 = s10, x11 = s11, x12 = s12, x13 = s13, x14 = s14, x15 = s15;
      for (let round = 0; round < 4; round++) {
        {
          const t = x00 + x12 | 0;
          x04 ^= t << 7 | t >>> 25;
        }
        {
          const t = x04 + x00 | 0;
          x08 ^= t << 9 | t >>> 23;
        }
        {
          const t = x08 + x04 | 0;
          x12 ^= t << 13 | t >>> 19;
        }
        {
          const t = x12 + x08 | 0;
          x00 ^= t << 18 | t >>> 14;
        }
        {
          const t = x05 + x01 | 0;
          x09 ^= t << 7 | t >>> 25;
        }
        {
          const t = x09 + x05 | 0;
          x13 ^= t << 9 | t >>> 23;
        }
        {
          const t = x13 + x09 | 0;
          x01 ^= t << 13 | t >>> 19;
        }
        {
          const t = x01 + x13 | 0;
          x05 ^= t << 18 | t >>> 14;
        }
        {
          const t = x10 + x06 | 0;
          x14 ^= t << 7 | t >>> 25;
        }
        {
          const t = x14 + x10 | 0;
          x02 ^= t << 9 | t >>> 23;
        }
        {
          const t = x02 + x14 | 0;
          x06 ^= t << 13 | t >>> 19;
        }
        {
          const t = x06 + x02 | 0;
          x10 ^= t << 18 | t >>> 14;
        }
        {
          const t = x15 + x11 | 0;
          x03 ^= t << 7 | t >>> 25;
        }
        {
          const t = x03 + x15 | 0;
          x07 ^= t << 9 | t >>> 23;
        }
        {
          const t = x07 + x03 | 0;
          x11 ^= t << 13 | t >>> 19;
        }
        {
          const t = x11 + x07 | 0;
          x15 ^= t << 18 | t >>> 14;
        }
        {
          const t = x00 + x03 | 0;
          x01 ^= t << 7 | t >>> 25;
        }
        {
          const t = x01 + x00 | 0;
          x02 ^= t << 9 | t >>> 23;
        }
        {
          const t = x02 + x01 | 0;
          x03 ^= t << 13 | t >>> 19;
        }
        {
          const t = x03 + x02 | 0;
          x00 ^= t << 18 | t >>> 14;
        }
        {
          const t = x05 + x04 | 0;
          x06 ^= t << 7 | t >>> 25;
        }
        {
          const t = x06 + x05 | 0;
          x07 ^= t << 9 | t >>> 23;
        }
        {
          const t = x07 + x06 | 0;
          x04 ^= t << 13 | t >>> 19;
        }
        {
          const t = x04 + x07 | 0;
          x05 ^= t << 18 | t >>> 14;
        }
        {
          const t = x10 + x09 | 0;
          x11 ^= t << 7 | t >>> 25;
        }
        {
          const t = x11 + x10 | 0;
          x08 ^= t << 9 | t >>> 23;
        }
        {
          const t = x08 + x11 | 0;
          x09 ^= t << 13 | t >>> 19;
        }
        {
          const t = x09 + x08 | 0;
          x10 ^= t << 18 | t >>> 14;
        }
        {
          const t = x15 + x14 | 0;
          x12 ^= t << 7 | t >>> 25;
        }
        {
          const t = x12 + x15 | 0;
          x13 ^= t << 9 | t >>> 23;
        }
        {
          const t = x13 + x12 | 0;
          x14 ^= t << 13 | t >>> 19;
        }
        {
          const t = x14 + x13 | 0;
          x15 ^= t << 18 | t >>> 14;
        }
      }
      const o = block & 1 ? tail : head;
      s00 = s00 + x00 | 0;
      out[o] = s00;
      s01 = s01 + x01 | 0;
      out[o + 1] = s01;
      s02 = s02 + x02 | 0;
      out[o + 2] = s02;
      s03 = s03 + x03 | 0;
      out[o + 3] = s03;
      s04 = s04 + x04 | 0;
      out[o + 4] = s04;
      s05 = s05 + x05 | 0;
      out[o + 5] = s05;
      s06 = s06 + x06 | 0;
      out[o + 6] = s06;
      s07 = s07 + x07 | 0;
      out[o + 7] = s07;
      s08 = s08 + x08 | 0;
      out[o + 8] = s08;
      s09 = s09 + x09 | 0;
      out[o + 9] = s09;
      s10 = s10 + x10 | 0;
      out[o + 10] = s10;
      s11 = s11 + x11 | 0;
      out[o + 11] = s11;
      s12 = s12 + x12 | 0;
      out[o + 12] = s12;
      s13 = s13 + x13 | 0;
      out[o + 13] = s13;
      s14 = s14 + x14 | 0;
      out[o + 14] = s14;
      s15 = s15 + x15 | 0;
      out[o + 15] = s15;
      if (block & 1)
        tail += 16;
      else
        head += 16;
    }
  }
  function scryptInit(password, salt, _opts) {
    const opts = checkOpts({
      dkLen: 32,
      asyncTick: 10,
      maxmem: SCRYPT_DEFAULT_MAXMEM
    }, _opts, "opts", ["N", "r", "p", "onProgress"]);
    const { N, r, p, dkLen, asyncTick, maxmem, onProgress } = opts;
    anumber(N, "N");
    anumber(r, "r");
    anumber(p, "p");
    anumber(dkLen, "dkLen");
    anumber(asyncTick, "asyncTick");
    anumber(maxmem, "maxmem");
    if (onProgress !== void 0 && typeof onProgress !== "function")
      throw new TypeError('"onProgress" must be a function');
    if (r < 1)
      throw new Error('"r" expected integer >= 1');
    const blockSize = 128 * r;
    const blockSize32 = blockSize / 4;
    const pow32 = Math.pow(2, 32);
    if (N <= 1 || (N & N - 1) !== 0 || N > pow32)
      throw new Error('"N" expected a power of 2, and 2^1 <= N <= 2^32');
    if (p < 1 || p > (pow32 - 1) * 32 / blockSize)
      throw new Error('"p" expected integer 1..((2^32 - 1) * 32) / (128 * r)');
    if (dkLen < 1 || dkLen > (pow32 - 1) * 32)
      throw new RangeError('"dkLen" expected integer 1..(2^32 - 1) * 32');
    _checkOutputLength(dkLen, "dkLen");
    const memUsed = blockSize * (N + p + 1);
    if (memUsed > maxmem)
      throw new RangeError('"maxmem" limit was hit: memUsed(128*r*(N+p+1))=' + memUsed + ", maxmem=" + maxmem);
    if (dkLen > maxmem)
      throw new RangeError('"maxmem" limit was hit: dkLen=' + dkLen + ", maxmem=" + maxmem);
    const bytes = kdfInputToBytes(password, "password");
    if (typeof salt !== "string")
      abytes(salt, void 0, "salt");
    const pwd = typeof password === "string" ? bytes : copyBytes(bytes);
    let B;
    let V;
    let tmp;
    try {
      const workspace = new Uint8Array(blockSize * p);
      B = workspace;
      scryptPbkdf2(pwd, salt, workspace.length, workspace);
      V = new Int32Array(blockSize32 * N);
      tmp = new Int32Array(blockSize32);
    } catch (error) {
      clean(pwd);
      if (B)
        clean(B);
      throw error;
    }
    const B32 = _i32(B);
    let blockMixCb;
    if (onProgress) {
      const totalBlockMix = 2 * N * p;
      const callbackPer = Math.max(Math.floor(totalBlockMix / 1e4), 1);
      let blockMixCnt = 0;
      blockMixCb = () => {
        blockMixCnt++;
        if (onProgress && (!(blockMixCnt % callbackPer) || blockMixCnt === totalBlockMix)) {
          try {
            onProgress(blockMixCnt / totalBlockMix);
          } catch (e) {
            clean(B, V, tmp, pwd);
            throw e;
          }
        }
      };
    }
    return { N, r, p, dkLen, blockSize32, V, B32, B, tmp, pwd, blockMixCb, asyncTick };
  }
  function scryptOutput(pwd, dkLen, B, V, tmp) {
    try {
      return scryptPbkdf2(pwd, B, dkLen);
    } finally {
      clean(B, V, tmp, pwd);
    }
  }
  async function scryptAsync(password, salt, opts) {
    const { N, r, p, dkLen, blockSize32, V, B32, B, tmp, pwd, blockMixCb, asyncTick } = scryptInit(password, salt, opts);
    const abort = () => clean(B, V, tmp, pwd);
    swapWordsIfBE(B32);
    const mask = N - 1;
    for (let pi = 0; pi < p; pi++) {
      const Pi = blockSize32 * pi;
      for (let i = 0; i < blockSize32; i++)
        V[i] = B32[Pi + i];
      let pos = 0;
      await asyncLoop(N - 1, asyncTick, () => {
        BlockMix(V, pos, V, pos += blockSize32, r);
        if (blockMixCb)
          blockMixCb();
      }, abort);
      BlockMix(V, (N - 1) * blockSize32, B32, Pi, r);
      if (blockMixCb)
        blockMixCb();
      let cur = B32;
      let curOff = Pi;
      let next = tmp;
      let nextOff = 0;
      await asyncLoop(N, asyncTick, () => {
        const j = (cur[curOff + blockSize32 - 16] & mask) >>> 0;
        const vj = j * blockSize32;
        for (let k = 0; k < blockSize32; k += 8) {
          const cp = curOff + k;
          const vp = vj + k;
          cur[cp] ^= V[vp];
          cur[cp + 1] ^= V[vp + 1];
          cur[cp + 2] ^= V[vp + 2];
          cur[cp + 3] ^= V[vp + 3];
          cur[cp + 4] ^= V[vp + 4];
          cur[cp + 5] ^= V[vp + 5];
          cur[cp + 6] ^= V[vp + 6];
          cur[cp + 7] ^= V[vp + 7];
        }
        BlockMix(cur, curOff, next, nextOff, r);
        const ta = cur;
        cur = next;
        next = ta;
        const to = curOff;
        curOff = nextOff;
        nextOff = to;
        if (blockMixCb)
          blockMixCb();
      }, abort);
    }
    swapWordsIfBE(B32);
    return scryptOutput(pwd, dkLen, B, V, tmp);
  }
  var swapWordsIfBE, scryptSha256, SCRYPT_DEFAULT_MAXMEM;
  var init_scrypt = __esm({
    "node_modules/@noble/hashes/scrypt.js"() {
      init_hmac();
      init_sha2();
      init_utils();
      swapWordsIfBE = swap32IfBE;
      scryptSha256 = /* @__PURE__ */ _createHasher(() => new _SHA256());
      SCRYPT_DEFAULT_MAXMEM = 1073743872;
    }
  });

  // entry.js
  var require_entry = __commonJS({
    "entry.js"() {
      init_scrypt();
      globalThis.nobleScryptAsync = scryptAsync;
    }
  });
  require_entry();
})();
