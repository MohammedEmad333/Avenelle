package com.mohammedemad333.avenelle

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class Avatar3DFilesTest {
    private fun lookup(path: String?, scheme: String = "https", host: String = "appassets.androidplatform.net") =
        Avatar3DFiles.lookup(scheme, host, path)

    @Test
    fun servesOnlyThePackagedFiles() {
        assertEquals("index.html" to "text/html", lookup("/avatar3d/index.html"))
        assertEquals("avatar3d.js" to "text/javascript", lookup("/avatar3d/avatar3d.js"))
        assertEquals("avenelle.glb" to "model/gltf-binary", lookup("/avatar3d/avenelle.glb"))
    }

    @Test
    fun refusesEverythingElse() {
        assertNull(lookup("/avatar3d/other.js"))
        assertNull(lookup("/avatar3d/../flutter_assets/index.html"))
        assertNull(lookup("/index.html"))
        assertNull(lookup("index.html"))
        assertNull(lookup(null))
        assertNull(lookup("/avatar3d/index.html", scheme = "http"))
        assertNull(lookup("/avatar3d/index.html", host = "example.com"))
    }
}
