package pt.ricardo.pinstalgia

import android.net.ConnectivityManager
import android.Manifest
import android.app.Activity
import android.content.ClipData
import android.content.ComponentName
import android.content.ContentUris
import android.content.ActivityNotFoundException
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Matrix
import android.location.Location
import android.location.LocationListener
import android.location.LocationManager
import android.media.ExifInterface
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Looper
import android.provider.DocumentsContract
import android.provider.MediaStore
import android.provider.OpenableColumns
import android.provider.Settings
import android.util.Size
import android.view.WindowManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayInputStream
import java.io.ByteArrayOutputStream
import java.io.File
import java.io.FileOutputStream
import java.io.InputStream
import java.util.UUID
import java.util.concurrent.Executors
import kotlin.concurrent.thread

// Ficheiros, fotos e posição. Tudo no telemóvel, sem contas nem serviços de fora.
class MainActivity : FlutterActivity() {
    private var canal: MethodChannel? = null
    private var pedido: MethodChannel.Result? = null
    private var origem: String = ""
    private var varios: List<Pair<String, String>> = listOf()
    private var variosTipo = ""
    private var pedidoGps: MethodChannel.Result? = null
    private var gpsLigado = false

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val c = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "pinstalgia/ficheiros")
        canal = c
        c.setMethodCallHandler { chamada, resposta ->
            when (chamada.method) {
                "guardar" -> {
                    origem = chamada.argument<String>("caminho") ?: ""
                    val i = Intent(Intent.ACTION_CREATE_DOCUMENT)
                    i.addCategory(Intent.CATEGORY_OPENABLE)
                    i.type = chamada.argument<String>("tipo") ?: "application/octet-stream"
                    i.putExtra(Intent.EXTRA_TITLE, chamada.argument<String>("nome") ?: "ficheiro")
                    escolher(i, GUARDAR, resposta)
                }
                "partilhar" -> {
                    try {
                        val f = File(chamada.argument<String>("caminho") ?: "")
                        val u = Entrega.endereco(this, f)
                        val i = Intent(Intent.ACTION_SEND)
                        i.type = chamada.argument<String>("tipo") ?: "application/octet-stream"
                        i.putExtra(Intent.EXTRA_STREAM, u)
                        i.putExtra(Intent.EXTRA_TEXT, chamada.argument<String>("texto") ?: "")
                        i.putExtra(Intent.EXTRA_SUBJECT, chamada.argument<String>("nome") ?: "")
                        i.clipData = ClipData.newRawUri(chamada.argument<String>("nome") ?: "", u)
                        i.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                        val folha = Intent.createChooser(i, null)
                        // Mandar para a própria app não serve de nada.
                        folha.putExtra(Intent.EXTRA_EXCLUDE_COMPONENTS, arrayOf(ComponentName(this, MainActivity::class.java)))
                        folha.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                        startActivity(folha)
                        resposta.success(true)
                    } catch (e: Exception) {
                        resposta.error("falhou", e.toString(), null)
                    }
                }
                "guardar_varios" -> {
                    varios = (chamada.argument<List<String>>("caminhos") ?: listOf()).zip(chamada.argument<List<String>>("nomes") ?: listOf())
                    variosTipo = chamada.argument<String>("tipo") ?: "application/octet-stream"
                    escolher(Intent(Intent.ACTION_OPEN_DOCUMENT_TREE), PASTA, resposta)
                }
                "pasta_escolher" -> {
                    val i = Intent(Intent.ACTION_OPEN_DOCUMENT_TREE)
                    i.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_WRITE_URI_PERMISSION or Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION)
                    escolher(i, PASTA_DA_COPIA, resposta)
                }
                "pasta_lista", "pasta_escreve", "pasta_le", "pasta_apaga" -> {
                    val que = chamada.method
                    val raiz = Uri.parse(chamada.argument<String>("uri") ?: "")
                    val sub = chamada.argument<String>("sub") ?: ""
                    val nome = chamada.argument<String>("nome") ?: ""
                    val caminho = chamada.argument<String>("caminho") ?: ""
                    copias.execute {
                        try {
                            val r: Any? = when (que) {
                                "pasta_lista" -> listarNaCopia(raiz, sub)
                                "pasta_escreve" -> escreverNaCopia(raiz, sub, nome, File(caminho))
                                "pasta_le" -> lerDaCopia(raiz, sub, nome, File(caminho))
                                else -> apagarDaCopia(raiz, sub, nome)
                            }
                            runOnUiThread { resposta.success(r) }
                        } catch (e: SecurityException) {
                            runOnUiThread { resposta.error("sem_acesso", e.toString(), null) }
                        } catch (e: Throwable) {
                            runOnUiThread { resposta.error("falhou", e.toString(), null) }
                        }
                    }
                }
                "abrir" -> {
                    val i = Intent(Intent.ACTION_OPEN_DOCUMENT)
                    i.addCategory(Intent.CATEGORY_OPENABLE)
                    i.type = "*/*"
                    escolher(i, ABRIR, resposta)
                }
                "galeria" -> {
                    if (chamada.argument<Boolean>("pedir") == true) {
                        pedidoGaleria?.success(null)
                        pedidoGaleria = resposta
                        requestPermissions(acessosDasFotos(), GALERIA)
                    } else {
                        listarGaleria(resposta)
                    }
                }
                "miniatura" -> {
                    val id = chamada.argument<Number>("id")?.toLong() ?: 0L
                    miniaturas.execute {
                        val b = try {
                            miniatura(id)
                        } catch (e: Throwable) {
                            null
                        }
                        runOnUiThread { resposta.success(b) }
                    }
                }
                "fotos_escolhidas" -> {
                    val ids = chamada.argument<LongArray>("ids") ?: LongArray(0)
                    val soLer = chamada.argument<Boolean>("so_local") == true
                    val calado = chamada.argument<Boolean>("calado") == true
                    thread {
                        try {
                            val r = fotos(ids.map { ContentUris.withAppendedId(MediaStore.Images.Media.EXTERNAL_CONTENT_URI, it) }, soLer, calado)
                            runOnUiThread { resposta.success(r) }
                        } catch (e: Throwable) {
                            runOnUiThread { resposta.error("falhou", e.toString(), null) }
                        }
                    }
                }
                "retratos" -> {
                    val caminhos = chamada.argument<List<String>>("caminhos")
                    val ids = chamada.argument<LongArray>("ids") ?: LongArray(0)
                    thread {
                        val r: List<String?> = if (caminhos != null) {
                            caminhos.map { c -> retrato { File(c).inputStream() } }
                        } else {
                            ids.map { n ->
                                val u = ContentUris.withAppendedId(MediaStore.Images.Media.EXTERNAL_CONTENT_URI, n)
                                retrato { contentResolver.openInputStream(u) }
                            }
                        }
                        runOnUiThread { resposta.success(r) }
                    }
                }
                "fotos" -> {
                    pedido?.success(null)
                    pedido = resposta
                    fotosDe = chamada.argument<String>("de") ?: "galeria"
                    soLocal = chamada.argument<Boolean>("so_local") == true
                    if (Build.VERSION.SDK_INT >= 29 && !tem(Manifest.permission.ACCESS_MEDIA_LOCATION)) {
                        // Sem isto o Android apaga o local das fotos. A pessoa pode recusar e continuar.
                        requestPermissions(arrayOf(Manifest.permission.ACCESS_MEDIA_LOCATION), LOCAL_DAS_FOTOS)
                    } else {
                        escolherFotos()
                    }
                }
                "recebido" -> {
                    val r = recebido
                    recebido = null
                    resposta.success(r)
                }
                "comprimir" -> {
                    val de = File(chamada.argument<String>("caminho") ?: "")
                    val jpeg = chamada.argument<Boolean>("jpeg") == true
                    thread {
                        try {
                            val b = BitmapFactory.decodeFile(de.path)
                            val s = ByteArrayOutputStream()
                            if (b != null) {
                                if (jpeg) b.compress(Bitmap.CompressFormat.JPEG, 88, s) else b.compress(leve(), QUALIDADE, s)
                                b.recycle()
                            }
                            val r = if (s.size() > 0) s.toByteArray() else null
                            runOnUiThread { resposta.success(r) }
                        } catch (e: Throwable) {
                            runOnUiThread { resposta.error("falhou", e.toString(), null) }
                        }
                    }
                }
                "tem_google_fotos" -> resposta.success(packageManager.getLaunchIntentForPackage(GOOGLE_FOTOS) != null)
                "gps" -> {
                    if (chamada.argument<Boolean>("ligar") == true) {
                        if (tem(Manifest.permission.ACCESS_COARSE_LOCATION) || tem(Manifest.permission.ACCESS_FINE_LOCATION)) {
                            resposta.success(ligarGps())
                        } else {
                            pedidoGps?.success("recusado")
                            pedidoGps = resposta
                            requestPermissions(
                                arrayOf(Manifest.permission.ACCESS_FINE_LOCATION, Manifest.permission.ACCESS_COARSE_LOCATION), GPS
                            )
                        }
                    } else {
                        gpsLigado = false
                        pararGps()
                        resposta.success("desligado")
                    }
                }
                "nome_do_aparelho" -> {
                    // O nome que a pessoa lhe deu, ou o modelo.
                    val dado = try { Settings.Global.getString(contentResolver, "device_name") } catch (e: Exception) { null }
                    resposta.success(if (dado.isNullOrBlank()) Build.MODEL else dado)
                }
                "rede_livre" -> {
                    // Ligado a uma rede que não gasta dados: Wi-Fi ou cabo.
                    val gestor = getSystemService(Context.CONNECTIVITY_SERVICE) as? ConnectivityManager
                    val livre = try { gestor?.activeNetwork != null && !gestor.isActiveNetworkMetered } catch (e: Exception) { false }
                    resposta.success(livre)
                }
                "acordado" -> {
                    // Com o ecrã apagado, o Android corta a ligação a meio da sincronização.
                    if (chamada.argument<Boolean>("sim") == true) {
                        window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                    } else {
                        window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                    }
                    resposta.success(null)
                }
                "definicoes" -> {
                    val i = if (chamada.argument<String>("de") == "gps") {
                        Intent(Settings.ACTION_LOCATION_SOURCE_SETTINGS)
                    } else {
                        Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.parse("package:$packageName"))
                    }
                    try {
                        startActivity(i)
                    } catch (e: Exception) {
                    }
                    resposta.success(null)
                }
                "ver" -> {
                    val i = Intent(Intent.ACTION_VIEW)
                    val tipo = chamada.argument<String>("tipo")
                    // Uma página da internet não leva tipo.
                    i.setDataAndType(Uri.parse(chamada.argument<String>("uri") ?: ""), if (tipo.isNullOrEmpty()) null else tipo)
                    i.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                    try {
                        startActivity(i)
                        resposta.success(true)
                    } catch (e: Exception) {
                        resposta.success(false)
                    }
                }
                else -> resposta.notImplemented()
            }
        }
    }

    // ---------- o que chega de outras apps ----------

    private var recebido: Map<String, Any?>? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        if (savedInstanceState == null) receber(intent)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        receber(intent)
    }

    /** Guarda uma cópia do ficheiro, ou o texto, e avisa a app. */
    private fun receber(i: Intent?) {
        if (i == null || (i.flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY) != 0) return
        @Suppress("DEPRECATION")
        val uri: Uri? = when (i.action) {
            Intent.ACTION_VIEW -> i.data
            Intent.ACTION_SEND -> i.getParcelableExtra<Uri>(Intent.EXTRA_STREAM)
            else -> null
        }
        if (uri != null) {
            // Só o que outra app entrega. Nunca um caminho para dentro desta.
            if (uri.scheme != "content") return
            thread {
                try {
                    val r = abrir(uri, "recebido.tmp")
                    runOnUiThread {
                        recebido = r
                        canal?.invokeMethod("recebido", null)
                    }
                } catch (e: Throwable) {
                }
            }
            return
        }
        val texto = if (i.action == Intent.ACTION_SEND) i.getStringExtra(Intent.EXTRA_TEXT) else null
        if (!texto.isNullOrBlank()) {
            recebido = mapOf("texto" to texto.take(2000))
            canal?.invokeMethod("recebido", null)
        }
    }

    // ---------- galeria ----------

    private var pedidoGaleria: MethodChannel.Result? = null
    private val miniaturas = Executors.newFixedThreadPool(4)

    private fun acessosDasFotos(): Array<String> {
        val l = ArrayList<String>()
        if (Build.VERSION.SDK_INT >= 33) l.add("android.permission.READ_MEDIA_IMAGES") else l.add(Manifest.permission.READ_EXTERNAL_STORAGE)
        if (Build.VERSION.SDK_INT >= 34) l.add("android.permission.READ_MEDIA_VISUAL_USER_SELECTED")
        if (Build.VERSION.SDK_INT >= 29) l.add(Manifest.permission.ACCESS_MEDIA_LOCATION)
        return l.toTypedArray()
    }

    private fun acessoAsFotos(): String = when {
        Build.VERSION.SDK_INT >= 33 && tem("android.permission.READ_MEDIA_IMAGES") -> "tudo"
        Build.VERSION.SDK_INT >= 34 && tem("android.permission.READ_MEDIA_VISUAL_USER_SELECTED") -> "algumas"
        Build.VERSION.SDK_INT < 33 && tem(Manifest.permission.READ_EXTERNAL_STORAGE) -> "tudo"
        else -> "recusado"
    }

    /** O número e a data de todas as fotos do telemóvel. As fotos em si não se abrem. */
    private fun listarGaleria(resposta: MethodChannel.Result) {
        val acesso = acessoAsFotos()
        if (acesso == "recusado") {
            resposta.success(mapOf("acesso" to acesso))
            return
        }
        thread {
            try {
                val ids = ArrayList<Long>()
                val quando = ArrayList<Long>()
                val colunas = arrayOf(MediaStore.Images.Media._ID, MediaStore.Images.Media.DATE_TAKEN, MediaStore.Images.Media.DATE_MODIFIED)
                contentResolver.query(MediaStore.Images.Media.EXTERNAL_CONTENT_URI, colunas, null, null, null)?.use {
                    while (it.moveToNext()) {
                        val tirada = if (it.isNull(1)) 0L else it.getLong(1)
                        ids.add(it.getLong(0))
                        quando.add(if (tirada > 0) tirada else it.getLong(2) * 1000)
                    }
                }
                val r = mapOf("acesso" to acesso, "ids" to ids.toLongArray(), "quando" to quando.toLongArray())
                runOnUiThread { resposta.success(r) }
            } catch (e: Throwable) {
                runOnUiThread { resposta.error("falhou", e.toString(), null) }
            }
        }
    }

    @Suppress("DEPRECATION")
    private fun miniatura(id: Long): ByteArray? {
        val b: Bitmap? = if (Build.VERSION.SDK_INT >= 29) {
            contentResolver.loadThumbnail(ContentUris.withAppendedId(MediaStore.Images.Media.EXTERNAL_CONTENT_URI, id), Size(256, 256), null)
        } else {
            MediaStore.Images.Thumbnails.getThumbnail(contentResolver, id, MediaStore.Images.Thumbnails.MINI_KIND, null)
        }
        if (b == null) return null
        val s = ByteArrayOutputStream()
        b.compress(Bitmap.CompressFormat.JPEG, 80, s)
        b.recycle()
        return s.toByteArray()
    }

    override fun onDestroy() {
        miniaturas.shutdownNow()
        super.onDestroy()
    }

    private var fotosDe = "galeria"

    /** Só interessa a data e o local: não se copia nenhuma foto. */
    private var soLocal = false

    private fun tem(p: String) = checkSelfPermission(p) == PackageManager.PERMISSION_GRANTED

    /** Abre a Galeria com seleção múltipla. Se não houver, ou se for pedido, abre os ficheiros. */
    private fun escolherFotos() {
        val tentativas = ArrayList<Intent>()
        if (fotosDe == "google") {
            for (acao in listOf(Intent.ACTION_GET_CONTENT, Intent.ACTION_PICK)) {
                val g = Intent(acao)
                g.type = "image/*"
                g.setPackage(GOOGLE_FOTOS)
                g.putExtra(Intent.EXTRA_ALLOW_MULTIPLE, true)
                tentativas.add(g)
            }
        } else if (fotosDe != "ficheiros") {
            val g = Intent(Intent.ACTION_PICK)
            g.setDataAndType(MediaStore.Images.Media.EXTERNAL_CONTENT_URI, "image/*")
            g.putExtra(Intent.EXTRA_ALLOW_MULTIPLE, true)
            if (Build.MANUFACTURER.equals("samsung", ignoreCase = true)) {
                val s = Intent(g)
                s.setPackage("com.sec.android.gallery3d")
                tentativas.add(s)
            }
            tentativas.add(g)
        }
        if (fotosDe != "google") {
            val f = Intent(Intent.ACTION_OPEN_DOCUMENT)
            f.addCategory(Intent.CATEGORY_OPENABLE)
            f.type = "image/*"
            f.putExtra(Intent.EXTRA_ALLOW_MULTIPLE, true)
            tentativas.add(f)
        }
        for (i in tentativas) {
            try {
                startActivityForResult(i, FOTOS)
                return
            } catch (e: Exception) {
                // Passa à forma seguinte.
            }
        }
        val r = pedido
        pedido = null
        r?.error("sem_seletor", "Sem app para escolher fotos", null)
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == GALERIA) {
            val r = pedidoGaleria ?: return
            pedidoGaleria = null
            listarGaleria(r)
        } else if (requestCode == LOCAL_DAS_FOTOS) {
            if (pedido != null) escolherFotos()
        } else if (requestCode == GPS) {
            val r = pedidoGps ?: return
            pedidoGps = null
            r.success(if (grantResults.any { it == PackageManager.PERMISSION_GRANTED }) ligarGps() else "recusado")
        }
    }

    // ---------- posição ----------

    private val ouvinte = object : LocationListener {
        override fun onLocationChanged(l: Location) = enviar(l)
        override fun onProviderEnabled(p: String) {}
        override fun onProviderDisabled(p: String) {}

        @Deprecated("Os Android antigos ainda a chamam")
        override fun onStatusChanged(p: String?, s: Int, e: Bundle?) {
        }
    }

    private fun enviar(l: Location) {
        if (!gpsLigado) return
        canal?.invokeMethod(
            "posicao",
            mapOf("lat" to l.latitude, "lon" to l.longitude, "erro" to l.accuracy.toDouble(), "hora" to l.time)
        )
    }

    private fun ligarGps(): String {
        gpsLigado = true
        val r = iniciarGps()
        if (r != "ligado") gpsLigado = false
        return r
    }

    private fun iniciarGps(): String {
        val lm = getSystemService(Context.LOCATION_SERVICE) as? LocationManager ?: return "sem_servico"
        var algum = false
        try {
            val todos = lm.getProviders(true)
            for (p in listOf(LocationManager.GPS_PROVIDER, LocationManager.NETWORK_PROVIDER)) {
                if (p !in todos) continue
                try {
                    lm.requestLocationUpdates(p, 2000L, 2f, ouvinte, Looper.getMainLooper())
                    algum = true
                    val ultima = lm.getLastKnownLocation(p)
                    if (ultima != null && System.currentTimeMillis() - ultima.time < 300000) enviar(ultima)
                } catch (e: SecurityException) {
                    // Só foi dada a posição aproximada: fica a rede.
                }
            }
        } catch (e: Exception) {
            return "sem_servico"
        }
        return if (algum) "ligado" else "sem_servico"
    }

    private fun pararGps() {
        (getSystemService(Context.LOCATION_SERVICE) as? LocationManager)?.removeUpdates(ouvinte)
    }

    override fun onStart() {
        super.onStart()
        if (gpsLigado) iniciarGps()
    }

    override fun onStop() {
        pararGps() // Fora do ecrã a app não segue ninguém.
        super.onStop()
    }

    // ---------- ficheiros ----------

    private fun escolher(i: Intent, codigo: Int, resposta: MethodChannel.Result) {
        pedido?.success(null)
        pedido = resposta
        try {
            startActivityForResult(i, codigo)
        } catch (e: ActivityNotFoundException) {
            pedido = null
            resposta.error("sem_seletor", e.message, null)
        }
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != GUARDAR && requestCode != PASTA && requestCode != ABRIR && requestCode != FOTOS && requestCode != PASTA_DA_COPIA) return
        val resposta = pedido ?: return
        pedido = null
        if (resultCode != Activity.RESULT_OK || data == null) {
            resposta.success(null)
            return
        }
        val de = origem
        val lista = varios
        val tipo = variosTipo
        thread {
            try {
                val r: Any? = when (requestCode) {
                    GUARDAR -> guardar(File(de), data.data!!)
                    PASTA -> guardarVarios(lista, tipo, data.data!!)
                    ABRIR -> abrir(data.data!!)
                    PASTA_DA_COPIA -> ficarComPasta(data.data!!)
                    else -> fotos(enderecos(data), soLocal)
                }
                runOnUiThread { resposta.success(r) }
            } catch (e: Throwable) {
                runOnUiThread { resposta.error("falhou", e.toString(), null) }
            }
        }
    }

    private fun guardar(de: File, para: Uri): String {
        try {
            contentResolver.openOutputStream(para, "w")!!.use { s -> de.inputStream().use { it.copyTo(s) } }
        } catch (e: Throwable) {
            // Não deixa para trás um ficheiro vazio ou a meio.
            try {
                DocumentsContract.deleteDocument(contentResolver, para)
            } catch (x: Exception) {
            }
            throw e
        }
        return para.toString()
    }

    /** Cria todos os ficheiros na pasta escolhida. Devolve quantos ficaram guardados. */
    private fun guardarVarios(l: List<Pair<String, String>>, tipo: String, pasta: Uri): Int {
        val dentro = DocumentsContract.buildDocumentUriUsingTree(pasta, DocumentsContract.getTreeDocumentId(pasta))
        var feitos = 0
        for ((caminho, nome) in l) {
            try {
                val novo = DocumentsContract.createDocument(contentResolver, dentro, tipo, nome) ?: continue
                guardar(File(caminho), novo)
                feitos++
            } catch (e: Exception) {
            }
        }
        return feitos
    }

    // ---------- a pasta da cópia automática ----------

    // Uma coisa de cada vez, e fora do ecrã.
    private val copias = Executors.newSingleThreadExecutor()

    /** O que já se sabe que está em cada pasta, para não perguntar por cada foto. */
    private val naCopia = HashMap<String, HashMap<String, Pair<Uri, Long>>>()
    private val pastasDaCopia = HashMap<String, Uri>()

    /** Guarda a autorização para esta pasta, para não voltar a perguntar. */
    private fun ficarComPasta(uri: Uri): Map<String, Any?> {
        contentResolver.takePersistableUriPermission(uri, Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_WRITE_URI_PERMISSION)
        return mapOf("uri" to uri.toString(), "nome" to nomeDoDocumento(raizDa(uri)))
    }

    private fun raizDa(uri: Uri): Uri = DocumentsContract.buildDocumentUriUsingTree(uri, DocumentsContract.getTreeDocumentId(uri))

    private fun nomeDoDocumento(d: Uri): String {
        contentResolver.query(d, arrayOf(DocumentsContract.Document.COLUMN_DISPLAY_NAME), null, null, null)?.use {
            if (it.moveToFirst()) return it.getString(0) ?: ""
        }
        return ""
    }

    private fun filhos(raiz: Uri, pasta: Uri): HashMap<String, Pair<Uri, Long>> {
        val o = HashMap<String, Pair<Uri, Long>>()
        val q = DocumentsContract.buildChildDocumentsUriUsingTree(raiz, DocumentsContract.getDocumentId(pasta))
        val colunas = arrayOf(
            DocumentsContract.Document.COLUMN_DOCUMENT_ID, DocumentsContract.Document.COLUMN_DISPLAY_NAME, DocumentsContract.Document.COLUMN_SIZE
        )
        contentResolver.query(q, colunas, null, null, null)?.use {
            while (it.moveToNext()) {
                val nome = it.getString(1) ?: continue
                o[nome] = Pair(DocumentsContract.buildDocumentUriUsingTree(raiz, it.getString(0)), if (it.isNull(2)) -1L else it.getLong(2))
            }
        }
        return o
    }

    /** A pasta "Pinstalgia" dentro da escolhida, ou a própria se já se chamar assim. E lá dentro, a [sub]. */
    private fun pastaDaCopia(raiz: Uri, sub: String, criar: Boolean): Uri? {
        val chave = "$raiz|$sub"
        pastasDaCopia[chave]?.let { return it }
        val base = if (sub.isEmpty()) raizDa(raiz) else pastaDaCopia(raiz, "", criar) ?: return null
        val nome = if (sub.isEmpty()) NA_COPIA else sub
        val r = if (sub.isEmpty() && nomeDoDocumento(base) == NA_COPIA) {
            base
        } else {
            filhos(raiz, base)[nome]?.first
                ?: if (criar) DocumentsContract.createDocument(contentResolver, base, DocumentsContract.Document.MIME_TYPE_DIR, nome) else null
        }
        if (r != null) pastasDaCopia[chave] = r
        return r
    }

    private fun conteudo(raiz: Uri, sub: String): HashMap<String, Pair<Uri, Long>> =
        naCopia.getOrPut("$raiz|$sub") { pastaDaCopia(raiz, sub, false)?.let { filhos(raiz, it) } ?: HashMap() }

    private fun listarNaCopia(raiz: Uri, sub: String): Map<String, Long> {
        // Pergunta sempre de novo: a pessoa pode ter mexido na pasta.
        naCopia.remove("$raiz|$sub")
        pastasDaCopia.clear()
        return conteudo(raiz, sub).mapValues { it.value.second }
    }

    private fun escreverNaCopia(raiz: Uri, sub: String, nome: String, de: File): Boolean {
        val pasta = pastaDaCopia(raiz, sub, true) ?: throw IllegalStateException("sem pasta")
        val la = conteudo(raiz, sub)
        fun cria(n: String): Uri = DocumentsContract.createDocument(contentResolver, pasta, "application/octet-stream", n) ?: throw IllegalStateException("nao criou $n")
        val velho = la[nome]?.first
        if (velho == null) {
            val novo = cria(nome)
            guardar(de, novo)
            la[nome] = Pair(novo, de.length())
            return true
        }
        // Primeiro escreve ao lado. Só depois tira o antigo, para nunca ficar só meia cópia.
        la["$nome.novo"]?.let { DocumentsContract.deleteDocument(contentResolver, it.first) }
        var novo = cria("$nome.novo")
        guardar(de, novo)
        la["$nome.novo"] = Pair(novo, de.length())
        DocumentsContract.deleteDocument(contentResolver, velho)
        la.remove(nome)
        val trocado = try {
            DocumentsContract.renameDocument(contentResolver, novo, nome)
        } catch (e: Exception) {
            null
        }
        if (trocado == null) {
            val outro = cria(nome)
            guardar(de, outro)
            DocumentsContract.deleteDocument(contentResolver, novo)
            novo = outro
        } else {
            novo = trocado
        }
        la.remove("$nome.novo")
        la[nome] = Pair(novo, de.length())
        return true
    }

    private fun lerDaCopia(raiz: Uri, sub: String, nome: String, para: File): Boolean {
        val d = conteudo(raiz, sub)[nome]?.first ?: return false
        contentResolver.openInputStream(d)!!.use { e -> FileOutputStream(para).use { e.copyTo(it) } }
        return true
    }

    private fun apagarDaCopia(raiz: Uri, sub: String, nome: String): Boolean {
        val d = conteudo(raiz, sub).remove(nome)?.first ?: return false
        return DocumentsContract.deleteDocument(contentResolver, d)
    }

    private fun abrir(uri: Uri, para: String = "aberto.tmp"): Map<String, Any?> {
        val f = File(cacheDir, para)
        contentResolver.openInputStream(uri)!!.use { e -> FileOutputStream(f).use { e.copyTo(it) } }
        var nome = ""
        contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use {
            if (it.moveToFirst()) nome = it.getString(0) ?: ""
        }
        return mapOf("caminho" to f.path, "nome" to nome)
    }

    private fun enderecos(data: Intent): List<Uri> {
        val uris = ArrayList<Uri>()
        val varias = data.clipData
        if (varias != null) {
            for (n in 0 until varias.itemCount) uris.add(varias.getItemAt(n).uri)
        } else {
            data.data?.let { uris.add(it) }
        }
        return uris
    }

    private fun fotos(uris: List<Uri>, soLer: Boolean, calado: Boolean = false): List<Map<String, Any?>> {
        val pasta = File(cacheDir, "fotos_lidas")
        pasta.deleteRecursively()
        pasta.mkdirs()
        val lidas = ArrayList<Map<String, Any?>>()
        val total = uris.size
        for (n in 0 until total) {
            if (!calado) runOnUiThread { canal?.invokeMethod("progresso", listOf(n + 1, total)) }
            val foto = try {
                foto(uris[n], pasta, soLer)
            } catch (e: Throwable) {
                null
            }
            lidas.add(foto ?: mapOf("caminho" to null))
        }
        return lidas
    }

    /** Lê data, local e orientação, e guarda uma cópia mais leve já direita. */
    private fun foto(uri: Uri, pasta: File, soLer: Boolean): Map<String, Any?>? {
        var quando: String? = null
        var lat: Double? = null
        var lon: Double? = null
        var volta = 1
        var como = "sem local"
        // O mesmo ficheiro por vários caminhos: o original, quando o Android o deixa ver, e a cópia normal.
        for ((nome, u) in caminhos(uri)) {
            val x = try {
                contentResolver.openInputStream(u)?.use { ExifInterface(it) }
            } catch (e: Throwable) {
                como += ", $nome: ${e.javaClass.simpleName}"
                null
            } ?: continue
            if (quando == null) {
                quando = x.getAttribute(ExifInterface.TAG_DATETIME_ORIGINAL) ?: x.getAttribute(ExifInterface.TAG_DATETIME)
                volta = x.getAttributeInt(ExifInterface.TAG_ORIENTATION, 1)
            }
            val c = local(x) ?: localEscondidoNoHeic(u)
            if (c != null) {
                lat = c.first
                lon = c.second
                como = nome
                break
            }
            como += ", $nome: vazio"
        }
        if (soLer) return mapOf("caminho" to "", "quando" to quando, "lat" to lat, "lon" to lon, "como" to como)
        val medidas = BitmapFactory.Options()
        medidas.inJustDecodeBounds = true
        contentResolver.openInputStream(uri)?.use { BitmapFactory.decodeStream(it, null, medidas) }
        val maior = maxOf(medidas.outWidth, medidas.outHeight)
        if (maior <= 0) return null
        val o = BitmapFactory.Options()
        o.inSampleSize = 1
        while (maior / (o.inSampleSize * 2) >= LADO) o.inSampleSize *= 2
        val b = contentResolver.openInputStream(uri)?.use { BitmapFactory.decodeStream(it, null, o) } ?: return null
        val k = minOf(1f, LADO.toFloat() / maxOf(b.width, b.height))
        val m = Matrix()
        m.postScale(k, k)
        m.postConcat(virar(volta))
        val feita = Bitmap.createBitmap(b, 0, 0, b.width, b.height, m, true)
        val f = File(pasta, UUID.randomUUID().toString() + ".webp")
        FileOutputStream(f).use { feita.compress(leve(), QUALIDADE, it) }
        if (feita !== b) feita.recycle()
        b.recycle()
        var mudada: Long? = null
        try {
            contentResolver.query(uri, arrayOf(DocumentsContract.Document.COLUMN_LAST_MODIFIED), null, null, null)?.use {
                if (it.moveToFirst() && !it.isNull(0)) mudada = it.getLong(0)
            }
        } catch (e: Exception) {
        }
        return mapOf("caminho" to f.path, "quando" to quando, "mudada" to mudada, "lat" to lat, "lon" to lon, "como" to como)
    }

    /**
     * Uma impressão da imagem em 64 pontos: em cada um, se a luz sobe ou desce para a direita.
     * A mesma foto dá quase a mesma, mesmo mais pequena ou comprimida.
     */
    private fun retrato(abre: () -> InputStream?): String? {
        try {
            val volta = try {
                abre()?.use { ExifInterface(it).getAttributeInt(ExifInterface.TAG_ORIENTATION, 1) } ?: 1
            } catch (e: Throwable) {
                1
            }
            val medidas = BitmapFactory.Options()
            medidas.inJustDecodeBounds = true
            abre()?.use { BitmapFactory.decodeStream(it, null, medidas) }
            val menor = minOf(medidas.outWidth, medidas.outHeight)
            if (menor <= 0) return null
            val o = BitmapFactory.Options()
            o.inSampleSize = 1
            while (menor / (o.inSampleSize * 2) >= 140) o.inSampleSize *= 2
            var b = abre()?.use { BitmapFactory.decodeStream(it, null, o) } ?: return null
            val m = virar(volta)
            if (!m.isIdentity) {
                val direita = Bitmap.createBitmap(b, 0, 0, b.width, b.height, m, true)
                if (direita !== b) b.recycle()
                b = direita
            }
            val w = b.width
            val h = b.height
            val p = IntArray(w * h)
            b.getPixels(p, 0, w, 0, 0, w, h)
            b.recycle()
            val soma = LongArray(72)
            val quantos = LongArray(72)
            for (y in 0 until h) {
                for (x in 0 until w) {
                    val c = p[y * w + x]
                    val k = (y * 8 / h) * 9 + x * 9 / w
                    soma[k] += (299L * ((c shr 16) and 255) + 587L * ((c shr 8) and 255) + 114L * (c and 255))
                    quantos[k]++
                }
            }
            val s = StringBuilder()
            var meio = 0
            var n = 0
            for (l in 0 until 8) {
                for (x in 0 until 8) {
                    val a = soma[l * 9 + x] / maxOf(1L, quantos[l * 9 + x])
                    val d = soma[l * 9 + x + 1] / maxOf(1L, quantos[l * 9 + x + 1])
                    meio = meio * 2 + (if (a < d) 1 else 0)
                    n++
                    if (n % 4 == 0) {
                        s.append(Integer.toHexString(meio))
                        meio = 0
                    }
                }
            }
            return s.toString()
        } catch (e: Throwable) {
            return null
        }
    }

    /** O que falta rodar para a foto ficar direita. */
    private fun virar(volta: Int): Matrix {
        val m = Matrix()
        when (volta) {
            2 -> m.postScale(-1f, 1f)
            3 -> m.postRotate(180f)
            4 -> m.postScale(1f, -1f)
            5 -> { m.postRotate(90f); m.postScale(-1f, 1f) }
            6 -> m.postRotate(90f)
            7 -> { m.postRotate(-90f); m.postScale(-1f, 1f) }
            8 -> m.postRotate(-90f)
        }
        return m
    }

    /** WebP: à mesma qualidade à vista, ocupa menos do que JPEG. */
    @Suppress("DEPRECATION")
    private fun leve(): Bitmap.CompressFormat =
        if (Build.VERSION.SDK_INT >= 30) Bitmap.CompressFormat.WEBP_LOSSY else Bitmap.CompressFormat.WEBP

    private fun caminhos(uri: Uri): List<Pair<String, Uri>> {
        val l = ArrayList<Pair<String, Uri>>()
        if (Build.VERSION.SDK_INT >= 29 && tem(Manifest.permission.ACCESS_MEDIA_LOCATION)) {
            val base = try {
                if (DocumentsContract.isDocumentUri(this, uri)) MediaStore.getMediaUri(this, uri) else uri
            } catch (e: Exception) {
                null
            }
            if (base != null && base.authority == MediaStore.AUTHORITY) {
                try {
                    l.add("original" to MediaStore.setRequireOriginal(base))
                } catch (e: Exception) {
                }
            }
        }
        l.add("cópia" to uri)
        return l
    }

    private fun local(x: ExifInterface): Pair<Double, Double>? {
        val c = FloatArray(2)
        if (!x.getLatLong(c)) return null
        val a = c[0].toDouble()
        val b = c[1].toDouble()
        // O Android troca o local escondido por zeros.
        if (a.isNaN() || b.isNaN() || (a == 0.0 && b == 0.0)) return null
        return Pair(a, b)
    }

    /** Alguns Android não leem o local dos HEIC. Aqui procura-se o bloco EXIF e lê-se como se fosse de um JPEG. */
    private fun localEscondidoNoHeic(uri: Uri): Pair<Double, Double>? {
        try {
            val b = contentResolver.openInputStream(uri)?.use { it.readBytes() } ?: return null
            if (b.size < 12 || String(b, 4, 4, Charsets.ISO_8859_1) != "ftyp") return null
            val marca = byteArrayOf(0x45, 0x78, 0x69, 0x66, 0, 0)
            var n = 0
            while (n < b.size - 16) {
                if (b[n] == marca[0] && (1..5).all { b[n + it] == marca[it] }) {
                    val c = b[n + 6].toInt()
                    if ((c == 0x49 || c == 0x4D) && b[n + 7].toInt() == c) {
                        val fim = minOf(b.size, n + 65000)
                        val t = fim - n + 2
                        val jpeg = byteArrayOf(-1, -40, -1, -31, (t shr 8).toByte(), t.toByte()) +
                            b.copyOfRange(n, fim) + byteArrayOf(-1, -39)
                        local(ExifInterface(ByteArrayInputStream(jpeg)))?.let { return it }
                    }
                }
                n++
            }
        } catch (e: Throwable) {
        }
        return null
    }

    companion object {
        private const val GOOGLE_FOTOS = "com.google.android.apps.photos"
        private const val GUARDAR = 7301
        private const val ABRIR = 7302
        private const val FOTOS = 7303
        private const val LOCAL_DAS_FOTOS = 7304
        private const val GPS = 7305
        private const val PASTA = 7306
        private const val GALERIA = 7307
        private const val PASTA_DA_COPIA = 7308
        private const val NA_COPIA = "Pinstalgia"
        private const val LADO = 1800
        private const val QUALIDADE = 82
    }
}
