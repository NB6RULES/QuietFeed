package com.nb6rules.quietfeed;

import android.content.Context;
import android.graphics.Bitmap;
import android.graphics.BitmapFactory;
import android.os.Handler;
import android.os.Looper;
import java.io.File;
import java.io.FileOutputStream;
import java.io.InputStream;
import java.net.HttpURLConnection;
import java.net.URL;
import java.util.HashMap;
import java.util.List;
import java.util.Map;

/**
 * Each site's own icon, fetched the way a browser shows one for a tab. Saved
 * on the phone and renewed monthly. Sent without cookies.
 */
final class Logos {
    private static final long MONTH = 30L * 86400_000;
    private final Map<String, Bitmap> images = new HashMap<>();

    Logos(Context context, List<Site> sites, Runnable changed) {
        File folder = context.getFilesDir();
        boolean stale = false;
        for (Site site : sites) {
            File file = new File(folder, "logo-" + site.id);
            Bitmap saved = BitmapFactory.decodeFile(file.getPath());
            if (saved != null) images.put(site.id, saved);
            stale |= old(saved, file);
        }
        if (!stale) return;
        Handler main = new Handler(Looper.getMainLooper());
        new Thread(() -> {
            for (Site site : sites) {
                File file = new File(folder, "logo-" + site.id);
                if (!old(BitmapFactory.decodeFile(file.getPath()), file)) continue;
                Bitmap image = fetch(site, file);
                if (image != null) main.post(() -> images.put(site.id, image));
            }
            main.post(changed);
        }, "logos").start();
    }

    private static boolean old(Bitmap saved, File file) {
        return saved == null || System.currentTimeMillis() - file.lastModified() > MONTH;
    }

    private static Bitmap fetch(Site site, File file) {
        try {
            HttpURLConnection link = (HttpURLConnection) new URL("https://www.google.com/s2/favicons?sz=128&domain=" + site.iconHost).openConnection();
            link.setConnectTimeout(10_000);
            link.setReadTimeout(10_000);
            if (link.getResponseCode() != 200) return null;
            byte[] data;
            try (InputStream in = link.getInputStream()) { data = Site.bytes(in); }
            Bitmap image = BitmapFactory.decodeByteArray(data, 0, data.length);
            if (image != null) try (FileOutputStream out = new FileOutputStream(file)) { out.write(data); }
            return image;
        } catch (java.io.IOException error) { return null; }
    }

    Bitmap get(Site site) { return images.get(site.id); }
}
