// 이 파일은 android/app/src/main/kotlin/<패키지 경로>/ 안에 MainActivity.kt 와 같은 폴더에 두세요.
// 아래 package 줄은 MainActivity.kt 맨 위의 package 줄과 똑같이 맞춰야 해요.
package com.example.timeblock

import android.appwidget.AppWidgetManager
import android.content.Context
import android.content.SharedPreferences
import android.widget.RemoteViews
import es.antonborri.home_widget.HomeWidgetLaunchIntent
import es.antonborri.home_widget.HomeWidgetProvider

class TimeBlockWidgetProvider : HomeWidgetProvider() {
    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray,
        widgetData: SharedPreferences
    ) {
        appWidgetIds.forEach { widgetId ->
            val views = RemoteViews(context.packageName, R.layout.timeblock_widget).apply {
                setTextViewText(R.id.widget_title, widgetData.getString("next_title", "TimeBlock을 열어주세요"))
                setTextViewText(R.id.widget_time, widgetData.getString("next_time", ""))
                setTextViewText(R.id.widget_room, widgetData.getString("next_room", ""))
                setTextViewText(R.id.widget_remain, widgetData.getString("next_remain", ""))

                // 위젯을 누르면 앱 실행
                val launchIntent = HomeWidgetLaunchIntent.getActivity(context, MainActivity::class.java)
                setOnClickPendingIntent(R.id.widget_root, launchIntent)
            }
            appWidgetManager.updateAppWidget(widgetId, views)
        }
    }
}
