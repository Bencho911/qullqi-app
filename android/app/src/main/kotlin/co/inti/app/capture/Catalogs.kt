package co.inti.app.capture

import android.content.Context
import android.content.SharedPreferences
import androidx.core.content.edit

/** El catálogo que está en uso: el más nuevo entre el que bajó del servidor y el que trae el APK. */
object Catalogs {
    @Volatile private var known: Catalog? = null

    fun current(c: Context): Catalog = known ?: load(c).also { known = it }

    /** Guarda uno más nuevo. `false` si no lo es o no sirve: se sigue con el que había. */
    fun offer(c: Context, json: String): Boolean {
        val catalog = Catalog.parse(json) ?: return false
        if (catalog.version <= current(c).version) return false
        prefs(c).edit(commit = true) { putString("json", json) }
        known = null
        return true
    }

    private fun load(c: Context): Catalog {
        val saved = prefs(c).getString("json", null)?.let(Catalog::parse)
        val best = listOfNotNull(saved, asset(c, "capture_catalog.json")).maxBy { it.version }
        // Solo existe en la versión de depuración: suma la app con que adb publica avisos de prueba.
        return asset(c, "capture_catalog_debug.json")?.let { best + it } ?: best
    }

    private fun asset(c: Context, name: String): Catalog? =
        runCatching { c.assets.open(name).bufferedReader().use { it.readText() } }.getOrNull()?.let(Catalog::parse)

    private fun prefs(c: Context): SharedPreferences =
        c.applicationContext.getSharedPreferences("inti.capture.catalog", Context.MODE_PRIVATE)
}
