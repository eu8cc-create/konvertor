package ru.konvertor.rubyn;

import android.content.BroadcastReceiver;
import android.content.Context;
import android.content.Intent;
import android.content.pm.PackageInstaller;
import android.widget.Toast;

/** Результат установки APK через PackageInstaller. */
public class InstallResultReceiver extends BroadcastReceiver {
    @Override
    public void onReceive(Context context, Intent intent) {
        int status = intent.getIntExtra(PackageInstaller.EXTRA_STATUS,
                PackageInstaller.STATUS_FAILURE);
        if (status == PackageInstaller.STATUS_SUCCESS) {
            Toast.makeText(context, "Обновление установлено", Toast.LENGTH_SHORT).show();
            return;
        }
        String message = intent.getStringExtra(PackageInstaller.EXTRA_STATUS_MESSAGE);
        String text = "Не удалось установить обновление";
        if (message != null && message.length() > 0) text += ": " + message;
        Toast.makeText(context, text, Toast.LENGTH_LONG).show();
    }
}
