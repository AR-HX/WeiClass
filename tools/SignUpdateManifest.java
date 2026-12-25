import java.io.*;
import java.nio.charset.StandardCharsets;
import java.nio.file.*;
import java.security.*;
import java.util.Base64;
import java.util.HexFormat;

/** Sign the exact version.json bytes. Keep the signing key on the release computer. */
class SignUpdateManifest {
  public static void main(String[] args) throws Exception {
    if(args.length != 5) throw new IllegalArgumentException("Usage: java SignUpdateManifest.java <keystore> <alias> <version.json> <signed-version.json> <expected signer SHA256>");
    String storePass = System.getenv("WEICLASS_STORE_PASSWORD");
    String keyPass = System.getenv("WEICLASS_KEY_PASSWORD");
    if(storePass == null || keyPass == null) throw new IllegalArgumentException("Set WEICLASS_STORE_PASSWORD and WEICLASS_KEY_PASSWORD securely");
    KeyStore store = KeyStore.getInstance(new File(args[0]), storePass.toCharArray());
    var cert = store.getCertificate(args[1]);
    var fp = HexFormat.of().formatHex(MessageDigest.getInstance("SHA-256").digest(cert.getEncoded()));
    if(!fp.equalsIgnoreCase(args[4])) throw new GeneralSecurityException("Signer does not match installed APK");
    byte[] payload = Files.readAllBytes(Path.of(args[2]));
    if(payload.length < 1 || payload.length > 700000) throw new IllegalArgumentException("Manifest size invalid");
    Signature sig = Signature.getInstance("SHA256withRSA");
    sig.initSign((PrivateKey)store.getKey(args[1], keyPass.toCharArray()));
    sig.update(payload);
    byte[] signed = sig.sign();
    sig.initVerify(cert.getPublicKey());
    sig.update(payload);
    if(!sig.verify(signed)) throw new GeneralSecurityException("Signature verification failed");
    String body = "{\n  \"payload\": \"" + Base64.getEncoder().encodeToString(payload) +
      "\",\n  \"signature\": \"" + Base64.getEncoder().encodeToString(signed) + "\"\n}\n";
    Files.writeString(Path.of(args[3]),body,StandardCharsets.UTF_8);
    System.out.println("Signed and verified manifest; signer SHA-256 " + fp);
  }
}
