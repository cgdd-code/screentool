// Entsperren mit Face ID, Fingerabdruck oder Gerätecode, nur in der Web-App (ADR 0009).
// Ein Passkey liefert über die WebAuthn-Erweiterung „prf“ einen geheimen Wert, den das Gerät nur nach dem Entsperren herausgibt.
// Damit wird das Datenbank-Passwort verschlüsselt abgelegt. Ohne „prf“ gibt es das Entsperren nicht, nie eine schwächere Lösung.
"use strict";

const STVUnlock = (() => {
  const KEY = "unlock", enc = (s) => new TextEncoder().encode(s), rnd = (n) => crypto.getRandomValues(new Uint8Array(n));
  let pending = null;   // angelegter Passkey, dessen geheimer Wert noch fehlt
  const fail = (message, props = {}) => Object.assign(new Error(message), props);
  const unsupported = () => fail(T`Dieses Gerät oder sein Passwortmanager unterstützt das sichere Entsperren nicht. Bitte weiter das Passwort eingeben.`);

  async function possible() {
    if (!STVWebApp.active || !window.isSecureContext || !window.PublicKeyCredential) return false;
    try {
      const can = await PublicKeyCredential.getClientCapabilities?.();
      if (can?.["extension:prf"] === false) return false;
      return await PublicKeyCredential.isUserVerifyingPlatformAuthenticatorAvailable();
    } catch { return false; }
  }

  const stored = () => STVCache.get(KEY).then((x) => x || null, () => null);

  /** Bit 2 der Flags: Das Gerät hat den Nutzer wirklich geprüft. */
  function verified(data) { return data && (new Uint8Array(data)[32] & 4) !== 0; }

  async function wrapKey(secret, salt, use) {
    const base = await crypto.subtle.importKey("raw", secret, "HKDF", false, ["deriveKey"]);
    return crypto.subtle.deriveKey({ name: "HKDF", hash: "SHA-256", salt, info: enc("screentool stv unlock v1") }, base, { name: "AES-GCM", length: 256 }, false, [use]);
  }

  /** Fragt das Gerät nach dem geheimen Wert zum Passkey; dabei erscheint Face ID, Fingerabdruck oder Gerätecode. */
  async function secretFor(id, salt) {
    const c = await navigator.credentials.get({ publicKey: { challenge: rnd(32), rpId: location.hostname, allowCredentials: [{ type: "public-key", id, transports: ["internal"] }],
      userVerification: "required", timeout: 60_000, extensions: { prf: { eval: { first: salt } } } } });
    const secret = c?.getClientExtensionResults().prf?.results?.first;
    if (!secret || !verified(c.response.authenticatorData)) throw unsupported();
    return secret;
  }

  function explain(e, text) {
    if (e.name === "NotAllowedError" || e.name === "AbortError") return fail(text, { cancelled: true });
    return e.name === "SecurityError" || e.name === "NotSupportedError" ? unsupported() : e;
  }

  /** Bittet das Gerät, den nicht mehr benötigten Passkey zu löschen. Nicht jeder Browser kann das. */
  function dispose(id) {
    const credentialId = btoa(String.fromCharCode(...new Uint8Array(id))).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
    try { window.PublicKeyCredential?.signalUnknownCredential?.({ rpId: location.hostname, credentialId })?.catch(() => {}); } catch { /* nur Aufräumen */ }
  }

  /** Muss direkt aus einem Klick kommen. `again` am Fehler: Der Passkey ist angelegt, ein zweiter Klick genügt. */
  async function setup(password) {
    let secret = null;
    if (!pending) {
      const salt = rnd(32);
      let c;
      try {
        c = await navigator.credentials.create({ publicKey: { challenge: rnd(32), rp: { id: location.hostname, name: "screentool viewer" }, user: { id: rnd(32), name: "screentool viewer", displayName: "screentool viewer" },
          pubKeyCredParams: [{ type: "public-key", alg: -7 }, { type: "public-key", alg: -257 }],
          authenticatorSelection: { authenticatorAttachment: "platform", residentKey: "required", requireResidentKey: true, userVerification: "required" },
          attestation: "none", timeout: 60_000, extensions: { prf: { eval: { first: salt } } } } });
      } catch (e) { throw explain(e, T`Nicht eingerichtet: Die Abfrage wurde abgebrochen oder ist abgelaufen.`); }
      const prf = c.getClientExtensionResults().prf;
      if (!prf?.enabled && !prf?.results?.first) { dispose(c.rawId); throw unsupported(); }
      pending = { id: c.rawId, salt };
      if (prf.results?.first && verified(c.response.getAuthenticatorData?.())) secret = prf.results.first;
    }
    const { id, salt } = pending;
    if (!secret) {
      try { secret = await secretFor(id, salt); } catch (e) {
        const x = explain(e, T`Fast fertig: Bitte noch einmal tippen und bestätigen.`);
        if (x.cancelled) x.again = true; else { pending = null; dispose(id); }
        throw x;
      }
    }
    const iv = rnd(12), box = await crypto.subtle.encrypt({ name: "AES-GCM", iv }, await wrapKey(secret, salt, "encrypt"), enc(password));
    const old = await stored();
    await STVCache.set({ [KEY]: { v: 1, id, salt, iv, box } });
    pending = null;
    if (old) dispose(old.id);
  }

  /** Liefert das Datenbank-Passwort. Muss direkt aus einem Klick kommen. */
  async function open() {
    const u = await stored();
    if (!u) throw fail(T`Das Entsperren ist nicht eingerichtet.`, { stale: true });
    let secret;
    try { secret = await secretFor(u.id, u.salt); } catch (e) { throw explain(e, T`Nicht entsperrt. Du kannst es noch einmal versuchen oder das Passwort eingeben.`); }
    try { return new TextDecoder().decode(await crypto.subtle.decrypt({ name: "AES-GCM", iv: u.iv }, await wrapKey(secret, u.salt, "decrypt"), u.box)); }
    catch { throw fail(T`Das hinterlegte Passwort ist nicht lesbar. Bitte das Passwort eingeben.`, { stale: true }); }
  }

  async function forget() {
    const u = await stored();
    pending = null;
    if (!u) return;
    await STVCache.drop(KEY);
    dispose(u.id);
  }

  return { possible, stored, setup, open, forget };
})();
