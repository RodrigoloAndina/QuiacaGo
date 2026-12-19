package com.quiacago.quiaca_go_conductor

import android.content.Context
import android.widget.RemoteViews
import androidx.core.app.NotificationCompat

internal fun NotificationCompat.Builder.withReadableTripText(
    context: Context,
    title: String,
    body: String
): NotificationCompat.Builder {
    fun content() = RemoteViews(context.packageName, R.layout.trip_event_notification).apply {
        setTextViewText(R.id.trip_notification_title, title)
        setTextViewText(R.id.trip_notification_body, body)
    }
    val headsUp = content().apply {
        setInt(R.id.trip_notification_body, "setMaxLines", 2)
    }
    return setContentTitle(title)
        .setContentText(body)
        .setStyle(NotificationCompat.DecoratedCustomViewStyle())
        .setCustomBigContentView(content())
        .setCustomHeadsUpContentView(headsUp)
}
