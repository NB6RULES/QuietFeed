package com.nb6rules.quietfeed;

import android.content.Context;
import android.graphics.Color;
import java.io.ByteArrayOutputStream;
import java.io.InputStream;
import java.util.ArrayList;
import java.util.List;
import org.json.JSONArray;
import org.json.JSONObject;

/** One entry from Sites.json, which the iPhone app also uses. */
final class Site {
    record Rule(String id, String label, String note, boolean on, String group) {}
    record Link(String name, String path) {}

    final String id, name, label, domain, iconHost, json;
    final int[] colors = new int[2];
    final int icon;
    final List<Rule> rules = new ArrayList<>();
    final List<Link> links = new ArrayList<>();

    private Site(JSONObject data) throws Exception {
        id = data.getString("id");
        name = data.getString("name");
        label = data.optString("short", name);
        domain = data.getString("domain");
        iconHost = data.getString("icon");
        json = data.toString();
        for (int i = 0; i < 2; i++) colors[i] = Color.parseColor("#" + data.getJSONArray("colors").getString(i));
        JSONArray groups = data.getJSONArray("groups");
        for (int i = 0; i < groups.length(); i++) {
            String group = groups.getJSONObject(i).getString("name");
            JSONArray items = groups.getJSONObject(i).getJSONArray("items");
            for (int j = 0; j < items.length(); j++) {
                JSONObject rule = items.getJSONObject(j);
                rules.add(new Rule(rule.getString("id"), rule.getString("label"), rule.getString("note"), rule.getBoolean("on"), group));
            }
        }
        JSONArray shortcuts = data.getJSONArray("links");
        for (int i = 0; i < shortcuts.length(); i++)
            links.add(new Link(shortcuts.getJSONArray(i).getString(0), shortcuts.getJSONArray(i).getString(1)));
        icon = switch (id) {
            case "youtube" -> R.drawable.site_youtube;
            case "ytmusic" -> R.drawable.site_ytmusic;
            case "instagram" -> R.drawable.site_instagram;
            case "facebook" -> R.drawable.site_facebook;
            case "tiktok" -> R.drawable.site_tiktok;
            case "x" -> R.drawable.site_x;
            default -> R.drawable.site_reddit;
        };
    }

    String root() {
        String[] parts = domain.split("\\.");
        return parts[parts.length - 2] + "." + parts[parts.length - 1];
    }
    boolean owns(String host) { return host.equals(root()) || host.endsWith("." + root()); }
    String url(String path) { return "https://" + domain + (path == null ? "/" : path); }

    static List<Site> load(Context context) {
        try {
            JSONArray data = new JSONArray(asset(context, "Sites.json"));
            List<Site> sites = new ArrayList<>();
            for (int i = 0; i < data.length(); i++) sites.add(new Site(data.getJSONObject(i)));
            return sites;
        } catch (Exception error) { throw new IllegalStateException("Sites.json", error); }
    }

    static String asset(Context context, String name) {
        try (InputStream in = context.getAssets().open(name)) { return new String(bytes(in), "UTF-8"); }
        catch (Exception error) { throw new IllegalStateException(name, error); }
    }

    static byte[] bytes(InputStream in) throws java.io.IOException {
        ByteArrayOutputStream out = new ByteArrayOutputStream();
        byte[] buffer = new byte[8192];
        for (int n; (n = in.read(buffer)) > 0; ) out.write(buffer, 0, n);
        return out.toByteArray();
    }
}
