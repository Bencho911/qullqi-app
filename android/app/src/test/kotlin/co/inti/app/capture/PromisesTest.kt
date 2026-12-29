package co.inti.app.capture

import java.io.File
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

/** Lo que no se puede cambiar sin darse cuenta, aunque el código compile. */
class PromisesTest {
    private val manifest = File("src/main/AndroidManifest.xml").readText()
    private val sources = File("src/main/kotlin/co/inti/app/capture").listFiles()!!.associate { it.name to it.readText() }

    @Test
    fun `el lector no cambia de nombre`() {
        // El permiso que dio cada persona está atado a este nombre. Si cambia, a todo el mundo se le quita.
        assertEquals("co.inti.app.capture.BankNotificationListener", BankNotificationListener::class.java.name)
        assertTrue("""android:name=".capture.BankNotificationListener"""" in manifest)
        assertTrue("android.permission.BIND_NOTIFICATION_LISTENER_SERVICE" in manifest)
        // Lo que WorkManager dejó en espera también se busca por el nombre.
        assertEquals("co.inti.app.capture.UploadWorker", UploadWorker::class.java.name)
        assertEquals("co.inti.app.capture.HealthWorker", HealthWorker::class.java.name)
    }

    @Test
    fun `nada del lector se escribe en los registros del teléfono`() {
        for ((name, code) in sources) {
            for (word in listOf("util.Log", "Log.", "println", "printStackTrace")) assertFalse("$name usa $word", word in code)
        }
    }

    @Test
    fun `nadie deshabilita el componente para revivirlo`() {
        for ((name, code) in sources) assertFalse(name, "setComponentEnabledSetting" in code)
    }

    @Test
    fun `sin HTTPS solo se habla con este computador, y solo en depuración`() {
        assertFalse("networkSecurityConfig" in manifest || "usesCleartextTraffic" in manifest)
        assertFalse(File("src/main/res/xml/network_security_config.xml").exists())
        val config = File("src/debug/res/xml/network_security_config.xml").readText()
        assertEquals(listOf("10.0.2.2", "localhost"), Regex(">([^<>\\s]+)</domain>").findAll(config).map { it.groupValues[1] }.toList())
    }
}
