package pt.ricardo.pinstalgia

import android.content.ContentProvider
import android.content.ContentValues
import android.content.Context
import android.database.Cursor
import android.database.MatrixCursor
import android.net.Uri
import android.os.ParcelFileDescriptor
import android.provider.OpenableColumns
import java.io.File
import java.io.FileNotFoundException

// Entrega a outra app o ficheiro de uma viagem, e só esse. Nada mais da app fica à vista.
class Entrega : ContentProvider() {
    companion object {
        private const val PASTA = "partilha"

        /** O ficheiro está em cache/partilha/<número>/<nome>. */
        fun endereco(c: Context, f: File): Uri {
            val numero = f.parentFile?.name ?: ""
            require(f.exists() && f.canonicalPath == File(File(File(c.cacheDir, PASTA), numero), f.name).canonicalPath)
            return Uri.Builder().scheme("content").authority(c.packageName + ".entrega").appendPath(numero).appendPath(f.name).build()
        }
    }

    private fun ficheiro(uri: Uri): File {
        val p = uri.pathSegments
        val raiz = File(context!!.cacheDir, PASTA).canonicalFile
        if (p.size != 2) throw FileNotFoundException()
        val f = File(File(raiz, p[0]), p[1]).canonicalFile
        // Um nome com ".." não sai desta pasta.
        if (f.parentFile?.parentFile != raiz || !f.isFile) throw FileNotFoundException()
        return f
    }

    override fun onCreate() = true

    override fun getType(uri: Uri) = "application/octet-stream"

    override fun openFile(uri: Uri, mode: String): ParcelFileDescriptor {
        if (mode != "r") throw SecurityException()
        return ParcelFileDescriptor.open(ficheiro(uri), ParcelFileDescriptor.MODE_READ_ONLY)
    }

    override fun query(uri: Uri, projection: Array<out String>?, selection: String?, selectionArgs: Array<out String>?, sortOrder: String?): Cursor? {
        val f = try { ficheiro(uri) } catch (e: Exception) { return null }
        val colunas = (projection ?: arrayOf(OpenableColumns.DISPLAY_NAME, OpenableColumns.SIZE)).filter { it == OpenableColumns.DISPLAY_NAME || it == OpenableColumns.SIZE }
        val c = MatrixCursor(colunas.toTypedArray(), 1)
        c.addRow(colunas.map { if (it == OpenableColumns.SIZE) f.length() else f.name })
        return c
    }

    override fun insert(uri: Uri, values: ContentValues?): Uri? = null
    override fun update(uri: Uri, values: ContentValues?, selection: String?, selectionArgs: Array<out String>?) = 0
    override fun delete(uri: Uri, selection: String?, selectionArgs: Array<out String>?) = 0
}
