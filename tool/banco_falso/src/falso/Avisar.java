package falso;

import android.app.Notification;
import android.app.NotificationChannel;
import android.app.NotificationManager;
import android.app.Person;
import android.content.BroadcastReceiver;
import android.content.Context;
import android.content.Intent;
import android.util.Base64;
import java.nio.charset.StandardCharsets;

/** Publica una notificación como lo haría la app de un banco. Los textos llegan en base64: adb daña las tildes. */
public class Avisar extends BroadcastReceiver {
    private static String text(Intent i, String key) {
        String v = i.getStringExtra(key);
        return v == null ? null : new String(Base64.decode(v, Base64.DEFAULT), StandardCharsets.UTF_8);
    }

    @Override
    public void onReceive(Context c, Intent i) {
        NotificationManager nm = c.getSystemService(NotificationManager.class);
        nm.createNotificationChannel(new NotificationChannel("avisos", "Movimientos", NotificationManager.IMPORTANCE_DEFAULT));
        int id = i.getIntExtra("id", 1);
        if (i.getBooleanExtra("quitar", false)) { nm.cancel(id); return; }
        String title = text(i, "titulo"), body = text(i, "texto"), sender = text(i, "remitente");
        long when = i.getLongExtra("cuando", System.currentTimeMillis());
        Notification.Builder b = new Notification.Builder(c, "avisos")
            .setSmallIcon(android.R.drawable.ic_dialog_info)
            .setContentTitle(title).setContentText(body).setWhen(when).setShowWhen(true);
        if (sender != null) {
            Notification.MessagingStyle style = new Notification.MessagingStyle(new Person.Builder().setName("Yo").build());
            for (String m : body.split("\n---\n")) style.addMessage(m, when, new Person.Builder().setName(sender).build());
            b.setStyle(style);
        } else if (i.getBooleanExtra("largo", true)) {
            b.setStyle(new Notification.BigTextStyle().bigText(body));
        }
        if (i.getBooleanExtra("resumen", false)) b.setGroup("g").setGroupSummary(true);
        nm.notify(id, b.build());
    }
}
