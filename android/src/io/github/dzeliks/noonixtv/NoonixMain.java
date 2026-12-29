package io.github.dzeliks.noonixtv;

import android.content.ComponentName;
import android.content.Intent;
import android.os.Bundle;

// the activity itself. NoonixActivity, the name the app always had, is now one of the launcher's entries
// (AndroidManifest.xml): each has its own icon and only the picked one is on
public class NoonixMain extends NoonixActivity {
    // started from an entry, qt takes it for a second activity and loads nothing (QtActivityBase
    // isLaunchedAsAlias), and looks for its libraries in the entry's metadata, which has none
    @Override
    public void onCreate(Bundle state) {
        Intent in = getIntent();
        if (in != null)
            setIntent(new Intent(in).setComponent(getComponentName()));
        super.onCreate(state);
    }

    @Override
    public ComponentName getComponentName() {
        return new ComponentName(getPackageName(), NoonixMain.class.getName());
    }
}
