package com.alcanzaglobalexim.tradedesk;

import android.app.Activity;
import android.app.DownloadManager;
import android.content.ContentValues;
import android.content.Context;
import android.content.Intent;
import android.content.res.Configuration;
import android.graphics.Color;
import android.net.Uri;
import android.os.Build;
import android.os.Bundle;
import android.os.Environment;
import android.print.PrintAttributes;
import android.print.PrintDocumentAdapter;
import android.print.PrintManager;
import android.view.View;
import android.view.Window;
import android.webkit.JavascriptInterface;
import android.webkit.ValueCallback;
import android.webkit.WebChromeClient;
import android.webkit.WebResourceRequest;
import android.webkit.WebSettings;
import android.webkit.WebView;
import android.webkit.WebViewClient;
import android.widget.Toast;

import java.io.File;
import java.io.FileOutputStream;
import java.io.OutputStream;
import java.nio.charset.Charset;

/** Alcanza Trade Desk for Android: the same Supabase-driven desk as the web and desktop apps, in a WebView. */
public class MainActivity extends Activity {
    private static final int FILE_PICK = 41;
    private WebView web;
    private ValueCallback<Uri[]> pendingUpload;

    @Override
    protected void onCreate(Bundle state) {
        super.onCreate(state);
        web = new WebView(this);
        setContentView(web);
        paintBars();

        WebSettings s = web.getSettings();
        s.setJavaScriptEnabled(true);
        s.setDomStorageEnabled(true);
        s.setDatabaseEnabled(true);
        s.setAllowFileAccess(true);
        s.setAllowFileAccessFromFileURLs(true);
        s.setAllowUniversalAccessFromFileURLs(true);
        s.setMediaPlaybackRequiresUserGesture(true);
        s.setTextZoom(100);
        s.setUserAgentString(s.getUserAgentString() + " AlcanzaTradeDeskAndroid/" + BuildInfo.VERSION);
        web.addJavascriptInterface(new Bridge(), "AndroidBridge");

        web.setWebViewClient(new WebViewClient() {
            @Override
            public boolean shouldOverrideUrlLoading(WebView v, WebResourceRequest req) { return openOutside(req.getUrl()); }
            @SuppressWarnings("deprecation")
            @Override
            public boolean shouldOverrideUrlLoading(WebView v, String url) { return openOutside(Uri.parse(url)); }
        });
        web.setWebChromeClient(new WebChromeClient() {
            @Override
            public boolean onShowFileChooser(WebView v, ValueCallback<Uri[]> cb, FileChooserParams p) {
                if (pendingUpload != null) pendingUpload.onReceiveValue(null);
                pendingUpload = cb;
                Intent i = new Intent(Intent.ACTION_GET_CONTENT);
                i.addCategory(Intent.CATEGORY_OPENABLE);
                i.setType("*/*");
                // Photos, videos and documents for the vault: several at once, filtered to what the page accepts
                if (p.getMode() == FileChooserParams.MODE_OPEN_MULTIPLE) i.putExtra(Intent.EXTRA_ALLOW_MULTIPLE, true);
                String[] types = p.getAcceptTypes();
                java.util.ArrayList<String> mimes = new java.util.ArrayList<String>();
                if (types != null) for (String t : types) for (String one : t.split(",")) { one = one.trim(); if (one.contains("/")) mimes.add(one); }
                if (!mimes.isEmpty()) i.putExtra(Intent.EXTRA_MIME_TYPES, mimes.toArray(new String[0]));
                try { startActivityForResult(Intent.createChooser(i, "Choose a file"), FILE_PICK); }
                catch (Exception e) { pendingUpload = null; return false; }
                return true;
            }
        });

        if (state != null) web.restoreState(state);
        else {
            String hash = "";
            Uri data = getIntent() != null ? getIntent().getData() : null;
            if (data != null && data.getFragment() != null) hash = "#" + data.getFragment();
            web.loadUrl("file:///android_asset/index.html" + hash);
        }
    }

    /** Links to other websites (news, official sites) open in the phone's browser. */
    private boolean openOutside(Uri u) {
        String scheme = u.getScheme() == null ? "" : u.getScheme();
        if (scheme.equals("file")) return false;
        try { startActivity(new Intent(Intent.ACTION_VIEW, u)); } catch (Exception ignored) { }
        return true;
    }

    private void paintBars() {
        boolean dark = (getResources().getConfiguration().uiMode & Configuration.UI_MODE_NIGHT_MASK) == Configuration.UI_MODE_NIGHT_YES;
        Window w = getWindow();
        int bg = dark ? Color.parseColor("#0E1016") : Color.parseColor("#F4F2EE");
        w.setStatusBarColor(bg);
        w.setNavigationBarColor(dark ? Color.parseColor("#151821") : Color.WHITE);
        int flags = 0;
        if (!dark) {
            flags |= View.SYSTEM_UI_FLAG_LIGHT_STATUS_BAR;
            if (Build.VERSION.SDK_INT >= 26) flags |= 0x00000010; // SYSTEM_UI_FLAG_LIGHT_NAVIGATION_BAR
        }
        w.getDecorView().setSystemUiVisibility(flags);
        w.getDecorView().setBackgroundColor(bg);
    }

    @Override
    public void onConfigurationChanged(Configuration c) { super.onConfigurationChanged(c); paintBars(); }

    @Override
    protected void onActivityResult(int req, int res, Intent data) {
        if (req == FILE_PICK && pendingUpload != null) {
            Uri[] picked = null;
            if (res == RESULT_OK && data != null) {
                if (data.getClipData() != null) {
                    int n = data.getClipData().getItemCount();
                    picked = new Uri[n];
                    for (int k = 0; k < n; k++) picked[k] = data.getClipData().getItemAt(k).getUri();
                } else if (data.getData() != null) picked = new Uri[]{data.getData()};
            }
            pendingUpload.onReceiveValue(picked);
            pendingUpload = null;
            return;
        }
        super.onActivityResult(req, res, data);
    }

    @Override
    public void onBackPressed() {
        // Close the menu drawer or a pop-up first, then go back through screens, then leave.
        web.evaluateJavascript("(function(){var d=document.getElementById('drawer');if(d&&!d.hidden){d.hidden=true;document.body.classList.remove('dr-open');return 'closed';}"
                + "var o=document.getElementById('overlay2');if(o&&o.innerHTML){o.innerHTML='';return 'closed';}"
                + "var p=document.getElementById('overlay');if(p&&p.innerHTML){if(window.closeOverlay)closeOverlay();else p.innerHTML='';return 'closed';}"
                + "if(location.hash&&location.hash!=='#dashboard'&&history.length>1){history.back();return 'back';}return 'exit';})()",
                new ValueCallback<String>() { @Override public void onReceiveValue(String v) { if (v != null && v.contains("exit")) MainActivity.super.onBackPressed(); } });
    }

    @Override
    protected void onSaveInstanceState(Bundle out) { super.onSaveInstanceState(out); web.saveState(out); }

    final class Bridge {
        @JavascriptInterface
        public String saveFile(String name, String text) {
            String safe = name.replaceAll("[^A-Za-z0-9._ -]", "_");
            byte[] bytes = text.getBytes(Charset.forName("UTF-8"));
            try {
                if (Build.VERSION.SDK_INT >= 29) {
                    ContentValues cv = new ContentValues();
                    cv.put("_display_name", safe);
                    cv.put("mime_type", safe.endsWith(".csv") ? "text/csv" : "text/plain");
                    cv.put("relative_path", "Download/Alcanza");
                    Uri uri = getContentResolver().insert(Uri.parse("content://media/external/downloads"), cv);
                    if (uri == null) return "";
                    OutputStream os = getContentResolver().openOutputStream(uri);
                    os.write(bytes); os.close();
                    return "Downloads/Alcanza/" + safe;
                }
                File dir = getExternalFilesDir(Environment.DIRECTORY_DOWNLOADS);
                if (dir == null) dir = getFilesDir();
                File f = new File(dir, safe);
                FileOutputStream fo = new FileOutputStream(f);
                fo.write(bytes); fo.close();
                return f.getAbsolutePath();
            } catch (Exception e) {
                return "";
            }
        }

        /** Downloads an original file from the document vault (admins and managers only; the link is short-lived). */
        @JavascriptInterface
        public void download(final String url, final String name, final String mime) {
            runOnUiThread(new Runnable() { @Override public void run() {
                String safe = name.replaceAll("[^A-Za-z0-9._ -]", "_");
                try {
                    if (!url.startsWith("https://")) return;
                    DownloadManager.Request r = new DownloadManager.Request(Uri.parse(url));
                    r.setTitle(safe);
                    r.setDescription("Alcanza Trade Desk");
                    if (mime != null && mime.length() > 0) r.setMimeType(mime);
                    r.setNotificationVisibility(DownloadManager.Request.VISIBILITY_VISIBLE_NOTIFY_COMPLETED);
                    if (Build.VERSION.SDK_INT >= 29) r.setDestinationInExternalPublicDir(Environment.DIRECTORY_DOWNLOADS, "Alcanza/" + safe);
                    else r.setDestinationInExternalFilesDir(MainActivity.this, Environment.DIRECTORY_DOWNLOADS, safe);
                    ((DownloadManager) getSystemService(Context.DOWNLOAD_SERVICE)).enqueue(r);
                } catch (Exception e) {
                    try { startActivity(new Intent(Intent.ACTION_VIEW, Uri.parse(url))); } catch (Exception ignored) { }
                }
            } });
        }

        @JavascriptInterface
        public void print() {
            runOnUiThread(new Runnable() { @Override public void run() {
                PrintManager pm = (PrintManager) getSystemService(Context.PRINT_SERVICE);
                PrintDocumentAdapter a = web.createPrintDocumentAdapter("Alcanza document");
                pm.print("Alcanza Trade Desk", a, new PrintAttributes.Builder().build());
            } });
        }

        @JavascriptInterface
        public void share(final String title, final String text) {
            runOnUiThread(new Runnable() { @Override public void run() {
                Intent i = new Intent(Intent.ACTION_SEND);
                i.setType("text/plain");
                i.putExtra(Intent.EXTRA_SUBJECT, title);
                i.putExtra(Intent.EXTRA_TEXT, text);
                try { startActivity(Intent.createChooser(i, title != null && title.startsWith("Quotation") ? "Send quote" : "Share")); } catch (Exception ignored) { }
            } });
        }

        @JavascriptInterface
        public void toast(final String msg) { runOnUiThread(new Runnable() { @Override public void run() { Toast.makeText(MainActivity.this, msg, Toast.LENGTH_SHORT).show(); } }); }
    }
}
