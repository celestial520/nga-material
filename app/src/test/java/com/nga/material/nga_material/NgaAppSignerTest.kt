package com.nga.material.nga_material

import com.nga.material.nga_material.core.nga.NgaAppSigner
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertTrue
import org.junit.Test

class NgaAppSignerTest {

    @Test
    fun md5Hex_matchesKnownVectors() {
        assertEquals("900150983cd24fb0d6963f7d28e17f72", NgaAppSigner.md5Hex("abc"))
        assertEquals("d41d8cd98f00b204e9800998ecf8427e", NgaAppSigner.md5Hex(""))
        assertEquals("089b4943ea034acfa445d050c7913e55", NgaAppSigner.md5Hex("中文测试"))
        assertEquals(
            "9e107d9d372bb6826bd81d3542a419d6",
            NgaAppSigner.md5Hex("The quick brown fox jumps over the lazy dog"),
        )
    }

    @Test
    fun makeClientChecksum_matchesKnownVector() {
        assertEquals(
            "c761e26c62692d01f947f6f3521cd8b31700000000",
            NgaAppSigner.makeClientChecksum("12345", ts = "1700000000"),
        )
    }

    @Test
    fun makeSign_usesAppIdUidTokenParamsTimestampSecretOrder() {
        val ts = "1700000000"
        assertEquals(
            "518b3859145d464c5a097fe7e515467c",
            NgaAppSigner.makeSign(
                accessUid = "1",
                ts = ts,
                secret = "abc",
            ),
        )
        assertEquals(
            NgaAppSigner.md5Hex("1010" + "1" + ts + "abc"),
            NgaAppSigner.makeSign(accessUid = "1", ts = ts, secret = "abc"),
        )
    }

    @Test
    fun buildSignedFields_containsOfficialParamsAndSign() {
        val ts = "1700000000"
        val fields = NgaAppSigner.buildSignedFields(
            params = mapOf("tid" to "123"),
            accessUid = "42",
            accessToken = "token",
            signParams = "123",
            ts = ts,
        )
        assertEquals("17", fields["__output"])
        assertEquals("utf-8", fields["__inchst"])
        assertEquals("1010", fields["app_id"])
        assertEquals("42", fields["access_uid"])
        assertEquals("token", fields["access_token"])
        assertEquals(ts, fields["t"])
        assertEquals("123", fields["tid"])
        assertEquals(
            NgaAppSigner.makeSign(
                accessUid = "42",
                accessToken = "token",
                signParams = "123",
                ts = ts,
            ),
            fields["sign"],
        )
    }

    @Test
    fun buildSignedHeaders_hasOfficialHeaders() {
        val headers = NgaAppSigner.buildSignedHeaders()
        assertTrue(headers["User-Agent"]!!.contains("Nga_Official/7.17.17"))
        assertEquals("gov.pianzong.androidnga", headers["X-Requested-With"])
        assertEquals("71717", headers["X-NGA-VERSION-CODE"])
        assertNotNull(headers["X-USER-AGENT"])
        assertNotNull(headers["X-NGA-CHANNEL"])
        assertNotNull(headers["Referer"])
    }

    @Test
    fun resolveTimestamp_prefersProvidedAndFallsBackToSeconds() {
        assertEquals("123", NgaAppSigner.resolveTimestamp("123"))
        val fallback = NgaAppSigner.resolveTimestamp(null)
        assertTrue(fallback.toLong() > 1_000_000_000L)
    }

    @Test
    fun constants_matchOfficialAndroidClient() {
        assertEquals("1010", NgaAppSigner.APP_ID)
        assertEquals("392e916a6d1d8b7523e2701470000c30bc2165a1", NgaAppSigner.SECRET)
        assertEquals("https://ngabbs.com", NgaAppSigner.APP_API_BASE_URL)
    }
}
