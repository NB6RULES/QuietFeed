package com.nb6rules.quietfeed;

import android.content.Context;
import android.content.SharedPreferences;
import java.util.List;
import org.json.JSONException;
import org.json.JSONObject;

/** Filter choices and how often each app is opened. */
final class Store {
    private static final double HALF_LIFE = 7 * 86400_000.0;
    final SharedPreferences prefs;

    Store(Context context) { prefs = context.getSharedPreferences("quietfeed", Context.MODE_PRIVATE); }

    boolean on(Site site, Site.Rule rule) { return prefs.getBoolean(site.id + "." + rule.id(), rule.on()); }
    boolean on(Site site, String id) {
        for (Site.Rule rule : site.rules) if (rule.id().equals(id)) return on(site, rule);
        return false;
    }
    void toggle(Site site, Site.Rule rule) {
        prefs.edit().putBoolean(site.id + "." + rule.id(), !on(site, rule)).apply();
    }
    void setAll(Site site, boolean on) {
        SharedPreferences.Editor edit = prefs.edit();
        for (Site.Rule rule : site.rules) edit.putBoolean(site.id + "." + rule.id(), on);
        edit.apply();
    }
    void reset(Site site) {
        SharedPreferences.Editor edit = prefs.edit();
        for (Site.Rule rule : site.rules) edit.remove(site.id + "." + rule.id());
        edit.apply();
    }
    int count(Site site) {
        int total = 0;
        for (Site.Rule rule : site.rules) if (on(site, rule)) total++;
        return total;
    }
    String json(Site site) {
        JSONObject values = new JSONObject();
        try { for (Site.Rule rule : site.rules) values.put(rule.id(), on(site, rule)); }
        catch (JSONException error) { throw new IllegalStateException(error); }
        return values.toString();
    }

    // Each open loses half its weight every week, so the banner follows current
    // habits. The iPhone app uses the same rule.
    private double score(Site site, long now) {
        float score = prefs.getFloat("score." + site.id, 0);
        long stamp = prefs.getLong("stamp." + site.id, now);
        return score * Math.pow(0.5, Math.max(0, now - stamp) / HALF_LIFE);
    }
    void opened(Site site) {
        long now = System.currentTimeMillis();
        prefs.edit().putFloat("score." + site.id, (float) score(site, now) + 1).putLong("stamp." + site.id, now).apply();
    }
    Site favourite(List<Site> sites) {
        long now = System.currentTimeMillis();
        Site best = null;
        for (Site site : sites) if (score(site, now) > (best == null ? 0 : score(best, now))) best = site;
        return best;
    }
}
