package net.homenetbridge.homenet_bridge;

import android.app.Activity;
import android.content.Intent;
import android.net.VpnService;
import android.os.Bundle;
import android.security.keystore.KeyGenParameterSpec;
import android.security.keystore.KeyProperties;
import android.util.Base64;
import com.wireguard.android.backend.GoBackend;
import com.wireguard.android.backend.Tunnel;
import com.wireguard.android.backend.Statistics;
import com.wireguard.config.Config;
import com.wireguard.crypto.KeyPair;
import java.io.ByteArrayInputStream;
import java.nio.charset.StandardCharsets;
import java.security.KeyStore;
import java.util.HashMap;
import java.util.Map;
import java.util.concurrent.Executors;
import java.util.concurrent.ExecutorService;
import javax.crypto.Cipher;
import javax.crypto.KeyGenerator;
import javax.crypto.SecretKey;
import javax.crypto.spec.GCMParameterSpec;
import io.flutter.embedding.android.FlutterActivity;
import io.flutter.embedding.engine.FlutterEngine;
import io.flutter.plugin.common.MethodCall;
import io.flutter.plugin.common.MethodChannel;

public final class BridgeActivity extends FlutterActivity {
    private static final ExecutorService queue = Executors.newSingleThreadExecutor();
    private static GoBackend backend;
    private static final Tunnel tunnel = new Tunnel() {
        public String getName() { return "HomeNetClient"; }
        public void onStateChange(State state) {}
    };
    private MethodChannel.Result pending;
    private MethodCall request;

    @Override public void configureFlutterEngine(FlutterEngine engine) {
        super.configureFlutterEngine(engine);
        if (backend == null) backend = new GoBackend(getApplicationContext());
        new MethodChannel(engine.getDartExecutor().getBinaryMessenger(), "net.homenetbridge/v1")
            .setMethodCallHandler((call, result) -> {
                if (call.method.equals("directory")) { result.success(getNoBackupFilesDir().getPath()); return; }
                if (call.method.equals("start")) {
                    Intent intent = VpnService.prepare(this);
                    if (intent != null) {
                        if (pending != null) { result.error("busy","VPN permission pending",null); return; }
                        pending=result; request=call;
                        startActivityForResult(intent, 1882);
                        return;
                    }
                }
                execute(call,result);
            });
    }
    @Override protected void onActivityResult(int code,int response,Intent data) {
        if (code != 1882 || pending == null) { super.onActivityResult(code,response,data); return; }
        if (response == Activity.RESULT_OK) execute(request,pending);
        else pending.error("permission","VPN permission denied",null);
        pending=null; request=null;
    }
    private void execute(MethodCall call,MethodChannel.Result result) {
        queue.execute(() -> {
            try {
                Map<String,Object> value=operation(call);
                runOnUiThread(() -> result.success(value));
            } catch (Exception e) {
                runOnUiThread(() -> result.error("vpn","WireGuard operation failed",null));
            }
        });
    }
    private Map<String,Object> operation(MethodCall call) throws Exception {
        String id = call.argument("id");
        if (id == null || !id.matches("[0-9a-f]{32}")) throw new IllegalArgumentException();
        String alias="bridge-"+id;
        Map<String,Object> out=new HashMap<>();
        boolean up=backend.getState(tunnel)==Tunnel.State.UP;
        if (call.method.equals("status")) {
            out.put("up",up);
            if (up) {
                Statistics s=backend.getStatistics(tunnel);
                out.put("rx",s.totalRx()); out.put("tx",s.totalTx());
                for (com.wireguard.crypto.Key k:s.peers()) {
                    Statistics.PeerStats peer=s.peer(k);
                    if (peer!=null) out.put("handshake",peer.latestHandshakeEpochMillis()/1000);
                }
            }
            return out;
        }
        if (call.method.equals("stop")) { backend.setState(tunnel,Tunnel.State.DOWN,null); return out; }
        if (up) throw new IllegalStateException();
        KeyStore store=KeyStore.getInstance("AndroidKeyStore"); store.load(null);
        android.content.SharedPreferences prefs=getSharedPreferences("keys",MODE_PRIVATE);
        if (call.method.equals("delete")) {
            store.deleteEntry(alias);
            if (!prefs.edit().remove(alias).commit()) throw new IllegalStateException();
            return out;
        }
        Cipher cipher=Cipher.getInstance("AES/GCM/NoPadding");
        if (call.method.equals("create")) {
            if (store.containsAlias(alias)) throw new IllegalStateException();
            KeyGenerator gen=KeyGenerator.getInstance("AES","AndroidKeyStore");
            gen.init(new KeyGenParameterSpec.Builder(alias,KeyProperties.PURPOSE_ENCRYPT | KeyProperties.PURPOSE_DECRYPT)
                .setBlockModes(KeyProperties.BLOCK_MODE_GCM).setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE).setKeySize(256).build());
            cipher.init(Cipher.ENCRYPT_MODE,gen.generateKey());
            KeyPair pair=new KeyPair();
            byte[] data=cipher.doFinal(pair.getPrivateKey().toBase64().getBytes(StandardCharsets.US_ASCII));
            String sealed=Base64.encodeToString(cipher.getIV(),Base64.NO_WRAP)+"."+Base64.encodeToString(data,Base64.NO_WRAP);
            if (!prefs.edit().putString(alias,sealed).commit()) throw new IllegalStateException();
            out.put("key",pair.getPublicKey().toBase64());
        } else if (call.method.equals("start")) {
            String[] parts=prefs.getString(alias,"").split("\\.");
            cipher.init(Cipher.DECRYPT_MODE,(SecretKey)store.getKey(alias,null),new GCMParameterSpec(128,Base64.decode(parts[0],Base64.DEFAULT)));
            String key=new String(cipher.doFinal(Base64.decode(parts[1],Base64.DEFAULT)),StandardCharsets.US_ASCII);
            String cfg=call.argument("config");
            cfg=cfg.replace("[Interface]","[Interface]\nPrivateKey = "+key);
            Config parsed=Config.parse(new ByteArrayInputStream(cfg.getBytes(StandardCharsets.UTF_8)));
            backend.setState(tunnel,Tunnel.State.UP,parsed);
        } else throw new IllegalArgumentException();
        return out;
    }
}
