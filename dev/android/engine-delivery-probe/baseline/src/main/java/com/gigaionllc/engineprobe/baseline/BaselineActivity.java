package com.gigaionllc.engineprobe.baseline;

import android.app.Activity;
import android.os.Bundle;
import android.widget.TextView;

public final class BaselineActivity extends Activity {
    @Override public void onCreate(Bundle state) {
        super.onCreate(state);
        TextView text = new TextView(this);
        text.setText("No Play Feature Delivery dependency");
        setContentView(text);
    }
}
