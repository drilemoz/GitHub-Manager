package br.com.githubmanager.app

import android.app.Activity
import android.app.AlertDialog
import android.content.Intent
import android.net.Uri
import android.provider.DocumentsContract
import android.provider.OpenableColumns
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.util.Locale

/** Scoped SAF access: never enumerate storage outside the selected tree. */
internal class SecretsFilePicker(private val activity: Activity) {
    private var pending: MethodChannel.Result? = null
    private var dialog: AlertDialog? = null

    fun start(filteredFolder: Boolean, result: MethodChannel.Result) {
        if (pending != null) {
            result.error("SECRETS_PICKER_BUSY", "Já existe uma seleção em andamento.", null)
            return
        }
        pending = result
        val intent = if (filteredFolder) {
            Intent(Intent.ACTION_OPEN_DOCUMENT_TREE)
        } else {
            Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                addCategory(Intent.CATEGORY_OPENABLE)
                type = "*/*"
                putExtra(Intent.EXTRA_MIME_TYPES, arrayOf("text/plain", "application/json", "text/json", "application/xml", "text/xml"))
            }
        }
        intent.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        try {
            activity.startActivityForResult(intent, if (filteredFolder) TREE_REQUEST else FILE_REQUEST)
        } catch (_: Exception) {
            fail("Não foi possível abrir o seletor de arquivos.")
        }
    }

    fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?): Boolean {
        if (requestCode != TREE_REQUEST && requestCode != FILE_REQUEST) return false
        if (pending == null) return true
        val uri = data?.data
        if (resultCode != Activity.RESULT_OK || uri == null) {
            finish(null)
        } else if (requestCode == TREE_REQUEST) {
            try {
                browse(uri, listOf(DocumentsContract.getTreeDocumentId(uri) to "Pasta selecionada"))
            } catch (_: Exception) {
                fail("Não foi possível acessar a pasta selecionada.")
            }
        } else {
            read(uri)
        }
        return true
    }

    private data class Entry(val id: String, val name: String, val directory: Boolean)

    private fun browse(tree: Uri, stack: List<Pair<String, String>>) {
        val request = pending ?: return
        Thread {
            try {
                val children = DocumentsContract.buildChildDocumentsUriUsingTree(tree, stack.last().first)
                val columns = arrayOf(
                    DocumentsContract.Document.COLUMN_DOCUMENT_ID,
                    DocumentsContract.Document.COLUMN_DISPLAY_NAME,
                    DocumentsContract.Document.COLUMN_MIME_TYPE,
                )
                val entries = mutableListOf<Entry>()
                val cursor = activity.contentResolver.query(children, columns, null, null, null)
                    ?: throw IllegalStateException("Unavailable folder")
                cursor.use {
                    while (it.moveToNext()) {
                        val id = it.getString(0) ?: continue
                        val name = it.getString(1) ?: continue
                        val directory = it.getString(2) == DocumentsContract.Document.MIME_TYPE_DIR
                        if (directory || isSupportedName(name)) entries.add(Entry(id, name, directory))
                    }
                }
                entries.sortWith(compareBy<Entry> { !it.directory }.thenBy { it.name.lowercase(Locale.ROOT) })
                activity.runOnUiThread {
                    if (pending !== request || activity.isFinishing || activity.isDestroyed) return@runOnUiThread
                    val labels = entries.map { if (it.directory) "📁 ${it.name}" else it.name }.toTypedArray()
                    val builder = AlertDialog.Builder(activity)
                        .setTitle(stack.last().second)
                        .setNegativeButton("Cancelar") { _, _ -> finish(null) }
                        .setOnCancelListener { finish(null) }
                    if (entries.isEmpty()) {
                        builder.setMessage("Nenhum arquivo compatível nesta pasta. Formatos: .env e variantes, TXT, JSON e XML.")
                    } else {
                        builder.setItems(labels) { _, index ->
                            val entry = entries[index]
                            if (entry.directory) browse(tree, stack + (entry.id to entry.name))
                            else read(DocumentsContract.buildDocumentUriUsingTree(tree, entry.id), entry.name)
                        }
                    }
                    if (stack.size > 1) {
                        builder.setNeutralButton("Voltar pasta") { _, _ -> browse(tree, stack.dropLast(1)) }
                    }
                    dialog = builder.show()
                }
            } catch (_: Exception) {
                activity.runOnUiThread {
                    if (pending === request) fail("Não foi possível listar a pasta selecionada.")
                }
            }
        }.start()
    }

    private fun read(uri: Uri, knownName: String? = null) {
        val request = pending ?: return
        Thread {
            try {
                val resolver = activity.contentResolver
                val name = knownName ?: resolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use {
                    if (it.moveToFirst()) it.getString(0) else null
                }
                require(name != null && isSupportedName(name)) { "Formato não suportado. Use .env, TXT, JSON ou XML." }
                val bytes = resolver.openInputStream(uri)?.use { input ->
                    val buffer = ByteArray(8192)
                    val output = ByteArrayOutputStream()
                    var total = 0
                    while (true) {
                        val count = input.read(buffer)
                        if (count == -1) break
                        total += count
                        require(total <= MAX_BYTES) { "O arquivo excede o limite de 6 MiB." }
                        output.write(buffer, 0, count)
                    }
                    output.toByteArray()
                } ?: throw IllegalStateException("Unavailable file")
                activity.runOnUiThread {
                    if (pending === request) finish(mapOf("name" to name, "bytes" to bytes))
                }
            } catch (error: Exception) {
                val message = if (error is IllegalArgumentException) {
                    // Only report our own fixed messages, never provider exceptions or file contents.
                    when (error.message) {
                        "O arquivo excede o limite de 6 MiB." -> "O arquivo excede o limite de 6 MiB."
                        "Formato não suportado. Use .env, TXT, JSON ou XML." -> "Formato não suportado. Use .env, TXT, JSON ou XML."
                        else -> "Não foi possível ler o arquivo selecionado."
                    }
                } else "Não foi possível ler o arquivo selecionado."
                activity.runOnUiThread { if (pending === request) fail(message) }
            }
        }.start()
    }

    fun cancel() {
        dialog?.dismiss()
        finish(null)
    }

    private fun finish(value: Any?) {
        val result = pending
        pending = null
        dialog = null
        result?.success(value)
    }

    private fun fail(message: String) {
        val result = pending
        pending = null
        dialog = null
        result?.error("SECRETS_PICKER", message, null)
    }

    companion object {
        private const val TREE_REQUEST = 7013
        private const val FILE_REQUEST = 7014
        private const val MAX_BYTES = 6 * 1024 * 1024

        internal fun isSupportedName(fileName: String): Boolean {
            val name = fileName.trim().lowercase(Locale.ROOT)
            return name == ".env" || name.startsWith(".env.") || name.endsWith(".env") ||
                name.endsWith(".txt") || name.endsWith(".json") || name.endsWith(".xml")
        }
    }
}
