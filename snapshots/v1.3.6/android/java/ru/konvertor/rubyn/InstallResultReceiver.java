package ru.konvertor.rubyn;

import android.content.BroadcastReceiver;
import android.content.Context;
import android.content.Intent;
import android.content.pm.PackageInstaller;
import android.util.Log;
import android.widget.Toast;

/** Результат установки APK через PackageInstaller. */
public class InstallResultReceiver extends BroadcastReceiver {
    private static final String TAG = "KonvertorUpdate";

    @Override
    public void onReceive(Context context, Intent intent) {
        int status = intent.getIntExtra(PackageInstaller.EXTRA_STATUS,
                PackageInstaller.STATUS_FAILURE);
        String message = intent.getStringExtra(PackageInstaller.EXTRA_STATUS_MESSAGE);

        if (status == PackageInstaller.STATUS_PENDING_USER_ACTION) {
            // Система просит показать экран подтверждения установки.
            Intent confirmation = intent.getParcelableExtra(Intent.EXTRA_INTENT);
            if (confirmation != null) {
                confirmation.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK);
                try {
                    context.startActivity(confirmation);
                    return;
                } catch (Exception e) {
                    Log.e(TAG, "Не удалось открыть установщик", e);
                }
            }
            Toast.makeText(context, "Не удалось открыть установщик обновления",
                    Toast.LENGTH_LONG).show();
            return;
        }

        if (status == PackageInstaller.STATUS_SUCCESS) {
            Toast.makeText(context, "Обновление установлено", Toast.LENGTH_SHORT).show();
            return;
        }

        Log.e(TAG, "Установка не удалась: status=" + status + " message=" + message);
        String text = "Не удалось установить обновление (код " + status + ")";
        if (message != null && message.length() > 0) text += ": " + message;
        Toast.makeText(context, text, Toast.LENGTH_LONG).show();
    }
}
