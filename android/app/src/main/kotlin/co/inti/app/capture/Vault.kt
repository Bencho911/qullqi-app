package co.inti.app.capture

import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import java.security.KeyStore
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

/**
 * AES-256 con una llave que no sale del teléfono. Si falla devuelve `null` y se guarda sin cifrar: cifrar no
 * puede costar un aviso, y lo que guarda Inti ya es privado de la app.
 */
object Vault {
    private const val ALIAS = "inti.capture.v1"
    private const val STORE = "AndroidKeyStore"
    private const val IV = 12

    /** Ya se vio que en este teléfono lo cifrado se deja abrir. */
    private var proven = false

    fun seal(plain: ByteArray): ByteArray? = runCatching {
        val cipher = cipher().apply { init(Cipher.ENCRYPT_MODE, key()) }
        val sealed = cipher.iv + cipher.doFinal(plain)
        if (!proven) proven = open(sealed).contentEquals(plain)
        sealed.takeIf { proven }
    }.getOrNull()

    fun open(sealed: ByteArray): ByteArray? = runCatching {
        cipher().apply { init(Cipher.DECRYPT_MODE, key(), GCMParameterSpec(128, sealed, 0, IV)) }
            .doFinal(sealed, IV, sealed.size - IV)
    }.getOrNull()

    private fun cipher() = Cipher.getInstance("AES/GCM/NoPadding")

    // De a uno: si dos hilos la crean a la vez, la segunda reemplaza a la primera y lo que esa cifró se pierde.
    @Synchronized
    private fun key(): SecretKey {
        val store = KeyStore.getInstance(STORE).apply { load(null) }
        (store.getKey(ALIAS, null) as? SecretKey)?.let { return it }
        val spec = KeyGenParameterSpec.Builder(ALIAS, KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT)
            .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
            .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
            .setKeySize(256)
            .build()
        return KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, STORE).apply { init(spec) }.generateKey()
    }
}
