package top.wherewego.vnt_app.vpn;

import android.app.Notification;
import android.app.NotificationChannel;
import android.app.NotificationManager;
import android.app.PendingIntent;
import android.content.Context;
import android.content.Intent;
import android.net.VpnService;
import android.os.Build;
import android.os.Handler;
import android.os.HandlerThread;
import android.os.Looper;
import android.os.ParcelFileDescriptor;
import android.system.OsConstants;
import android.util.Log;

import androidx.core.app.NotificationCompat;
import androidx.core.content.ContextCompat;

import java.io.IOException;
import java.util.ArrayDeque;
import java.util.List;

import io.flutter.plugin.common.MethodChannel;
import top.wherewego.vnt_app.FlutterMethodChannel;
import top.wherewego.vnt_app.MainActivity;
import top.wherewego.vnt_app.R;
import top.wherewego.vnt_app.VntNotificationService;

public class MyVpnService extends VpnService {
    private static final String TAG = "MyVpnService";
    private static final ArrayDeque<NetworkRequest> pendingStarts = new ArrayDeque<>();
    private static MyVpnService service;

    private final Handler main = new Handler(Looper.getMainLooper());
    private HandlerThread worker;
    private Handler operations;
    private VpnPacketRouter router;
    private boolean foreground;
    private int networkOperations;

    public static void addNetwork(Context context, int id, DeviceConfig config,
                                  MethodChannel.Result result) {
        NetworkRequest request = new NetworkRequest(id, config, result);
        if (service != null && service.foreground) {
            service.addNetwork(request);
            return;
        }
        pendingStarts.add(request);
        if (pendingStarts.size() == 1) {
            try {
                ContextCompat.startForegroundService(context, new Intent(context, MyVpnService.class));
            } catch (RuntimeException e) {
                failPendingStarts(e);
            }
        }
    }

    public static void removeNetwork(int id, MethodChannel.Result result) {
        updateNetworks(result, router -> {
            router.removeNetwork(id);
            return null;
        });
    }

    public static void removeAllNetworks(MethodChannel.Result result) {
        updateNetworks(result, router -> {
            router.close();
            return null;
        });
    }

    private static void updateNetworks(MethodChannel.Result result, NetworkOperation operation) {
        MyVpnService current = service;
        if (current == null || !current.foreground) {
            result.success(null);
            return;
        }
        current.runOperation(result, operation);
    }

    public static boolean protectSocketFd(int fd) {
        return service != null && service.protect(fd);
    }

    @Override
    public void onCreate() {
        super.onCreate();
        service = this;
        worker = new HandlerThread("vnt-vpn");
        worker.start();
        operations = new Handler(worker.getLooper());
        router = new VpnPacketRouter(worker.getLooper().getQueue(), this::establish,
                () -> main.post(this::stopFromSystem));
    }

    @Override
    public int onStartCommand(Intent intent, int flags, int startId) {
        try {
            if (!foreground) {
                createNotificationChannel();
                startForeground(VntNotificationService.NOTIFICATION_ID, buildForegroundNotification());
                foreground = true;
            }
            while (!pendingStarts.isEmpty()) {
                addNetwork(pendingStarts.removeFirst());
            }
        } catch (RuntimeException e) {
            failPendingStarts(e);
            stopSelf();
        }
        return START_NOT_STICKY;
    }

    private void addNetwork(NetworkRequest request) {
        runOperation(request.result, router -> router.addNetwork(request.id, request.config));
    }

    private void runOperation(MethodChannel.Result result, NetworkOperation operation) {
        networkOperations++;
        operations.post(() -> {
            try {
                Object value = operation.run(router);
                completeOperation(result, value, null, router.isEmpty());
            } catch (Exception e) {
                completeOperation(result, null, e, router.isEmpty());
            }
        });
    }

    private void completeOperation(MethodChannel.Result result, Object value, Exception error,
                                   boolean empty) {
        main.post(() -> {
            networkOperations--;
            if (empty && networkOperations == 0 && foreground) {
                foreground = false;
                stopForeground(true);
                stopSelf();
            }
            if (error == null) {
                result.success(value);
            } else {
                reportError(result, error);
            }
        });
    }

    private ParcelFileDescriptor establish(List<DeviceConfig> configs) throws IOException {
        Builder builder = new Builder()
                .allowFamily(OsConstants.AF_INET)
                .allowFamily(OsConstants.AF_INET6)
                .setBlocking(false)
                .setSession(getString(R.string.app_name));
        int mtu = Integer.MAX_VALUE;
        for (DeviceConfig config : configs) {
            mtu = Math.min(mtu, config.mtu);
            builder.addAddress(IpUtils.intToIpAddress(config.virtualIp),
                    config.virtualNetwork.prefixLength());
            for (DeviceConfig.Route route : config.routes) {
                builder.addRoute(IpUtils.intToIpAddress(route.destination()), route.prefixLength());
            }
        }
        ParcelFileDescriptor tunnel = builder.setMtu(mtu).establish();
        if (tunnel == null) {
            throw new IOException("Android VPN 授权已失效");
        }
        return tunnel;
    }

    @Override
    public void onRevoke() {
        main.post(this::stopFromSystem);
    }

    private void stopFromSystem() {
        if (!foreground) {
            return;
        }
        foreground = false;
        stopForeground(true);
        stopSelf();
        FlutterMethodChannel.stopVnt();
    }

    @Override
    public void onDestroy() {
        boolean notifyFlutter = foreground;
        foreground = false;
        if (service == this) {
            service = null;
        }
        operations.post(() -> {
            router.close();
            worker.quitSafely();
        });
        super.onDestroy();
        if (notifyFlutter) {
            FlutterMethodChannel.stopVnt();
        }
    }

    private static void failPendingStarts(Exception error) {
        while (!pendingStarts.isEmpty()) {
            reportError(pendingStarts.removeFirst().result, error);
        }
    }

    private static void reportError(MethodChannel.Result result, Exception error) {
        Log.w(TAG, "更新 VPN 失败", error);
        result.error("VPN_ERROR", error.getMessage(), null);
    }

    private void createNotificationChannel() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) {
            return;
        }
        NotificationManager manager = getSystemService(NotificationManager.class);
        NotificationChannel channel = new NotificationChannel(
                VntNotificationService.CHANNEL_ID,
                getString(R.string.notification_channel_name),
                NotificationManager.IMPORTANCE_LOW
        );
        channel.setDescription(getString(R.string.notification_channel_description));
        channel.setShowBadge(false);
        manager.createNotificationChannel(channel);
    }

    private Notification buildForegroundNotification() {
        Intent openApp = new Intent(this, MainActivity.class)
                .setFlags(Intent.FLAG_ACTIVITY_NEW_TASK | Intent.FLAG_ACTIVITY_CLEAR_TOP);
        PendingIntent contentIntent = PendingIntent.getActivity(
                this, 0, openApp, PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_IMMUTABLE);
        return new NotificationCompat.Builder(this, VntNotificationService.CHANNEL_ID)
                .setSmallIcon(R.drawable.ic_stat_icon)
                .setContentTitle(getString(R.string.app_name))
                .setContentText("VNT 虚拟网络正在运行")
                .setContentIntent(contentIntent)
                .setCategory(NotificationCompat.CATEGORY_SERVICE)
                .setOngoing(true)
                .setOnlyAlertOnce(true)
                .setPriority(NotificationCompat.PRIORITY_LOW)
                .build();
    }

    private record NetworkRequest(int id, DeviceConfig config, MethodChannel.Result result) {}

    private interface NetworkOperation {
        Object run(VpnPacketRouter router) throws Exception;
    }
}
