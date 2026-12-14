package dev.sourajit.spendsense;

import android.app.Activity;
import android.os.Build;
import android.os.Bundle;
import android.os.Handler;
import android.os.Looper;
import android.os.SystemClock;
import android.content.ActivityNotFoundException;
import android.content.Intent;
import android.speech.RecognizerIntent;
import io.flutter.embedding.android.FlutterFragmentActivity;
import io.flutter.embedding.engine.FlutterEngine;
import io.flutter.plugin.common.MethodChannel;
import java.util.ArrayList;

public final class MainActivity extends FlutterFragmentActivity {
    private static final int RECOGNIZE = 8824;
    private MethodChannel.Result speechResult;
    private boolean splashFinished = Build.VERSION.SDK_INT < 31;
    private MethodChannel.Result pendingSplash;

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        long started = SystemClock.elapsedRealtime();

        super.onCreate(savedInstanceState);

        if (Build.VERSION.SDK_INT >= 31) {
            getSplashScreen().setOnExitAnimationListener(view -> {
                long elapsed = SystemClock.elapsedRealtime() - started;
                long remaining = 1750L;

                new Handler(Looper.getMainLooper()).postDelayed(() -> {
                    view.remove();
                    splashFinished = true;

                    if (pendingSplash != null) {
                        pendingSplash.success(true);
                        pendingSplash = null;
                    }
                }, remaining);
            });
        }
    }

    @Override
    public void configureFlutterEngine(FlutterEngine engine) {
        super.configureFlutterEngine(engine);

        new MethodChannel(
            engine.getDartExecutor().getBinaryMessenger(),
            "spendsense/splash"
        ).setMethodCallHandler((call, result) -> {
            if ("waitForNativeSplash".equals(call.method)) {
                if (splashFinished) {
                    result.success(true);
                } else {
                    pendingSplash = result;
                }
            } else {
                result.notImplemented();
            }
        });
        new MethodChannel(engine.getDartExecutor().getBinaryMessenger(), "spendsense/voice")
            .setMethodCallHandler((call, result) -> {
                if (!call.method.equals("recognize")) {
                    result.notImplemented();
                    return;
                }
                if (speechResult != null) {
                    result.error("busy", "Speech recognition is already open.", null);
                    return;
                }
                Intent request = new Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH)
                    .putExtra(RecognizerIntent.EXTRA_LANGUAGE_MODEL, RecognizerIntent.LANGUAGE_MODEL_FREE_FORM)
                    .putExtra(RecognizerIntent.EXTRA_LANGUAGE, "en-IN")
                    .putExtra(RecognizerIntent.EXTRA_MAX_RESULTS, 1)
                    .putExtra(RecognizerIntent.EXTRA_PROMPT, "Say the amount and what it was for");
                speechResult = result;
                try {
                    startActivityForResult(request, RECOGNIZE);
                } catch (ActivityNotFoundException | SecurityException error) {
                    speechResult = null;
                    result.error("unavailable", "No speech recognizer is available. Enter the transaction manually.", null);
                }
            });
    }

    @Override
    protected void onActivityResult(int request, int resultCode, Intent data) {
        super.onActivityResult(request, resultCode, data);
        if (request != RECOGNIZE || speechResult == null) return;
        MethodChannel.Result result = speechResult;
        speechResult = null;
        if (resultCode != Activity.RESULT_OK || data == null) {
            result.success(null);
            return;
        }
        ArrayList<String> candidate = data.getStringArrayListExtra(RecognizerIntent.EXTRA_RESULTS);
        result.success(candidate == null || candidate.isEmpty() ? null : candidate.get(0));
    }

    @Override
    protected void onDestroy() {
        if (speechResult != null) {
            speechResult.success(null);
            speechResult = null;
        }
        super.onDestroy();
    }
}
