package com.nb6rules.quietfeed;

import java.io.InputStream;
import java.net.HttpURLConnection;
import java.net.URL;
import java.security.MessageDigest;
import org.json.JSONArray;
import org.json.JSONObject;

/**
 * SponsorBlock lookup. Only the first 4 characters of the video ID's hash are
 * sent, which matches many videos, so the server can't tell which one is open.
 */
final class Sponsors {
    private Sponsors() {}

    /** The segments as a JSON list of [start, end], "[]" when none, or null when the lookup failed. */
    static String find(String id) {
        try {
            StringBuilder hash = new StringBuilder();
            for (byte b : MessageDigest.getInstance("SHA-256").digest(id.getBytes("UTF-8"))) hash.append(String.format("%02x", b));
            HttpURLConnection link = (HttpURLConnection) new URL("https://sponsor.ajay.app/api/skipSegments/"
                + hash.substring(0, 4) + "?category=sponsor&actionType=skip").openConnection();
            link.setConnectTimeout(8_000);
            link.setReadTimeout(10_000);
            int code = link.getResponseCode();
            if (code == 404) return "[]";
            if (code != 200) return null;
            JSONArray list;
            try (InputStream in = link.getInputStream()) { list = new JSONArray(new String(Site.bytes(in), "UTF-8")); }
            JSONArray out = new JSONArray();
            for (int i = 0; i < list.length(); i++) {
                JSONObject video = list.getJSONObject(i);
                if (!id.equals(video.optString("videoID"))) continue;
                JSONArray marked = video.optJSONArray("segments");
                for (int j = 0; marked != null && j < marked.length(); j++) {
                    JSONArray pair = marked.getJSONObject(j).optJSONArray("segment");
                    if (pair == null || pair.length() != 2) continue;
                    double start = pair.getDouble(0), end = pair.getDouble(1);
                    if (start >= 0 && end > start) out.put(new JSONArray().put(start).put(end));
                }
            }
            return out.toString();
        } catch (Exception error) { return null; }
    }
}
