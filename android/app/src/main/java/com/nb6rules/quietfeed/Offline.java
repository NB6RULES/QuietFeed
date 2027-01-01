package com.nb6rules.quietfeed;

import android.content.Context;
import android.media.MediaMetadataRetriever;
import android.os.Handler;
import android.os.Looper;
import android.widget.Toast;
import com.yausername.youtubedl_android.YoutubeDL;
import com.yausername.youtubedl_android.YoutubeDLRequest;
import java.io.File;
import java.io.IOException;
import java.util.Arrays;
import java.util.Comparator;
import java.util.UUID;
import kotlin.Unit;

/** One transfer at a time, independent of the web page and activity lifetime. */
final class Offline {
    static Offline active;
    private final Context context;
    private final String process = UUID.randomUUID().toString();
    private final String id;
    final String title;
    private final boolean music;
    private volatile boolean cancelled;
    volatile String status = "Preparing…";

    private Offline(Context context, String id, String title, boolean music) {
        this.context = context.getApplicationContext();
        this.id = id;
        this.title = title;
        this.music = music;
    }

    static File directory(Context context) { return new File(context.getFilesDir(), "Offline"); }

    static File[] saved(Context context) {
        File[] files = directory(context).listFiles(f -> f.getName().matches("[a-zA-Z0-9_-]{11}[.](mp4|m4a)"));
        if (files == null) return new File[0];
        Arrays.sort(files, Comparator.comparingLong(File::lastModified).reversed());
        return files;
    }

    static void start(Context context, String id, String title, boolean music) {
        if (active != null || !id.matches("[a-zA-Z0-9_-]{11}")) return;
        Offline job = new Offline(context, id, title, music);
        active = job;
        new Thread(job::download, "Offline").start();
    }

    void cancel() {
        cancelled = true;
        status = "Cancelling…";
        new Thread(() -> YoutubeDL.getInstance().destroyProcessById(process)).start();
    }

    private void download() {
        File library = directory(context);
        File work = new File(library, "partial");
        File target = new File(library, id + (music ? ".m4a" : ".mp4"));
        String result;
        try {
            if (target.isFile()) result = "Already saved in Offline";
            else {
                if (!work.mkdirs() && !work.isDirectory()) throw new IOException();
                clear(work);
                File temp = new File(work, target.getName());
                YoutubeDL engine = YoutubeDL.getInstance();
                engine.init(context);
                YoutubeDLRequest request = new YoutubeDLRequest("https://www.youtube.com/watch?v=" + id)
                    .addOption("--ignore-config").addOption("--no-playlist").addOption("--no-mtime")
                    .addOption("--match-filter", "!is_live").addOption("--no-simulate")
                    .addOption("-f", music ? "bestaudio[ext=m4a]" : "best[ext=mp4][vcodec^=avc1]")
                    .addOption("-o", temp.getAbsolutePath());
                if (cancelled) throw new IOException();
                engine.execute(request, process, (percent, seconds, line) -> {
                    if (!cancelled && percent >= 0) status = "Downloading " + Math.round(percent) + "%";
                    return Unit.INSTANCE;
                });
                MediaMetadataRetriever check = new MediaMetadataRetriever();
                try {
                    check.setDataSource(temp.getAbsolutePath());
                    if (!"yes".equals(check.extractMetadata(MediaMetadataRetriever.METADATA_KEY_HAS_AUDIO))
                        || !music && !"yes".equals(check.extractMetadata(MediaMetadataRetriever.METADATA_KEY_HAS_VIDEO)))
                        throw new IOException();
                } finally { check.release(); }
                if (cancelled || !temp.renameTo(target)) throw new IOException();
                new Store(context).prefs.edit().putString("offline." + target.getName(), title).apply();
                result = "Saved in Offline";
            }
        } catch (Exception error) {
            result = cancelled ? "Cancelled" : "Couldn’t save this item. Check availability, connection and storage.";
        } finally { clear(work); }
        String message = result;
        new Handler(Looper.getMainLooper()).post(() -> {
            active = null;
            Toast.makeText(context, message, Toast.LENGTH_LONG).show();
        });
    }

    private static void clear(File work) {
        File[] files = work.listFiles();
        if (files != null) for (File file : files) file.delete();
    }
}
