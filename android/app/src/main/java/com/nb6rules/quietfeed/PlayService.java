package com.nb6rules.quietfeed;

import android.app.Notification;
import android.app.NotificationChannel;
import android.app.NotificationManager;
import android.app.PendingIntent;
import android.app.Service;
import android.content.Context;
import android.content.Intent;
import android.content.pm.ServiceInfo;
import android.graphics.drawable.Icon;
import android.media.MediaMetadata;
import android.media.session.MediaSession;
import android.media.session.PlaybackState;
import android.os.Build;
import android.os.IBinder;

/** Keeps a video or song playing with the screen off or Quiet Feed in the background, with controls on the lock screen. */
public final class PlayService extends Service {
    interface Remote { void toggle(); void stop(); }
    static Remote remote;
    private static final String TOGGLE = "toggle", STOP = "stop";
    private static String title = "Quiet Feed";
    private static boolean playing = true;
    private MediaSession session;

    static void show(Context context, String now, boolean on) {
        title = now;
        playing = on;
        try {
            Intent intent = new Intent(context, PlayService.class);
            if (Build.VERSION.SDK_INT >= 26) context.startForegroundService(intent); else context.startService(intent);
        } catch (RuntimeException refused) { /* Android didn't allow it right now. Playback may stop. */ }
    }
    static void hide(Context context) { context.stopService(new Intent(context, PlayService.class)); }

    @Override public IBinder onBind(Intent intent) { return null; }

    @Override public int onStartCommand(Intent intent, int flags, int id) {
        String action = intent == null ? null : intent.getAction();
        if (STOP.equals(action)) {
            if (remote != null) remote.stop();
            stopSelf();
            return START_NOT_STICKY;
        }
        if (TOGGLE.equals(action)) toggle(); else post();
        return START_NOT_STICKY;
    }

    private void toggle() {
        if (remote != null) remote.toggle();
        playing = !playing;
        post();
    }

    private void post() {
        NotificationManager notes = getSystemService(NotificationManager.class);
        if (Build.VERSION.SDK_INT >= 26) notes.createNotificationChannel(new NotificationChannel("play", "Playing", NotificationManager.IMPORTANCE_LOW));
        if (session == null) {
            session = new MediaSession(this, "QuietFeed");
            session.setCallback(new MediaSession.Callback() {
                @Override public void onPlay() { if (!playing) toggle(); }
                @Override public void onPause() { if (playing) toggle(); }
                @Override public void onStop() { if (remote != null) remote.stop(); stopSelf(); }
            });
            session.setActive(true);
        }
        session.setMetadata(new MediaMetadata.Builder().putString(MediaMetadata.METADATA_KEY_TITLE, title).build());
        session.setPlaybackState(new PlaybackState.Builder()
            .setActions(PlaybackState.ACTION_PLAY | PlaybackState.ACTION_PAUSE | PlaybackState.ACTION_PLAY_PAUSE | PlaybackState.ACTION_STOP)
            .setState(playing ? PlaybackState.STATE_PLAYING : PlaybackState.STATE_PAUSED, PlaybackState.PLAYBACK_POSITION_UNKNOWN, 1).build());
        PendingIntent open = PendingIntent.getActivity(this, 0, new Intent(this, MainActivity.class), PendingIntent.FLAG_IMMUTABLE);
        Notification.Builder note = Build.VERSION.SDK_INT >= 26 ? new Notification.Builder(this, "play") : new Notification.Builder(this);
        note.setSmallIcon(R.drawable.play).setContentTitle(title).setContentText("Quiet Feed").setContentIntent(open)
            .setOngoing(playing).setVisibility(Notification.VISIBILITY_PUBLIC)
            .addAction(new Notification.Action.Builder(Icon.createWithResource(this, playing ? R.drawable.pause : R.drawable.play), playing ? "Pause" : "Play", action(TOGGLE)).build())
            .addAction(new Notification.Action.Builder(Icon.createWithResource(this, R.drawable.close), "Stop", action(STOP)).build())
            .setStyle(new Notification.MediaStyle().setMediaSession(session.getSessionToken()).setShowActionsInCompactView(0, 1));
        if (Build.VERSION.SDK_INT >= 29) startForeground(1, note.build(), ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PLAYBACK);
        else startForeground(1, note.build());
    }

    private PendingIntent action(String name) {
        return PendingIntent.getService(this, name.hashCode(), new Intent(this, PlayService.class).setAction(name), PendingIntent.FLAG_IMMUTABLE);
    }

    @Override public void onDestroy() {
        if (session != null) session.release();
        super.onDestroy();
    }
}
