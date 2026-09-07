package com.fitset.smoke;

import android.app.Activity;
import android.os.Bundle;
import android.util.Log;
import android.widget.TextView;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;

public final class SmokeActivity extends Activity {
    static {
        System.loadLibrary("fitset_jni");
    }

    private static native int runSmoke();

    private final ExecutorService worker = Executors.newSingleThreadExecutor();
    private volatile boolean disposed;

    @Override
    public void onCreate(Bundle state) {
        super.onCreate(state);
        TextView output = new TextView(this);
        output.setText("Running Fitset");
        setContentView(output);

        // The worker owns native objects until runSmoke has released them.
        worker.execute(new Runnable() {
            @Override
            public void run() {
                int code = runSmoke();
                Log.i("FitsetSmoke", code == 0 ? "PASS native model and WFC" : "FAIL " + code);

                runOnUiThread(new Runnable() {
                    @Override
                    public void run() {
                        if (!disposed) {
                            output.setText(code == 0 ? "Fitset PASS" : "Fitset FAIL");
                        }
                    }
                });
            }
        });
    }

    @Override
    public void onDestroy() {
        disposed = true;
        worker.shutdown();
        super.onDestroy();
    }
}
