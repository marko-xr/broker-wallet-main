package com.nmodigital.brokerwallet

/**
 * The deterministic part of the native media-batch share: which MIME type an
 * `ACTION_SEND_MULTIPLE` intent declares for a batch, and which distinct types
 * its `ClipDescription` lists.
 *
 * Kotlin standard library only (no Android classes), so each rule can be read
 * and checked on its own. Nothing here knows a path, a link or a record.
 */
internal object MultiMediaShareFormat {

    /**
     * The type the intent declares for a batch of files that proved these types.
     *
     * Every type identical gives that exact type. Different types of one family
     * (several image formats, or several video formats) give `family/slash-star`.
     * Photos and videos together give the all-types wildcard, the honest type of
     * a mix; the `ClipDescription` still lists every real type, and the request
     * carries no message (a message beside an all-types batch makes WhatsApp take
     * the share as text). Anything else, a type of another family or one that is
     * not shaped like `type/subtype`, is refused with an [IllegalArgumentException].
     * A batch is never declared as a family it is not.
     */
    fun commonMimeType(mimeTypes: List<String>): String {
        val types = normalized(mimeTypes)
        require(types.isNotEmpty()) { "a batch has types" }
        val first = types.first()
        if (types.all { it == first }) return first
        val families = types.map { family(it) }.toSet()
        if (families == MEDIA_FAMILIES) return ALL_TYPES
        require(families.size == 1 && families.first() in MEDIA_FAMILIES) {
            "a batch is photos and videos"
        }
        return "${families.first()}/*"
    }

    /** The two families a batch is made of. */
    private val MEDIA_FAMILIES = setOf("image", "video")

    /** The declared type of a batch that mixes photos and videos. */
    const val ALL_TYPES = "*/*"

    /** `image` for `image/jpeg`; `*` for anything that is not `type/subtype`. */
    fun family(mimeType: String): String {
        val slash = mimeType.indexOf('/')
        return if (slash <= 0) "*" else mimeType.substring(0, slash)
    }

    /** Every distinct type, in the order each was first seen. */
    fun distinctMimeTypes(mimeTypes: List<String>): List<String> =
        normalized(mimeTypes).distinct()

    private fun normalized(mimeTypes: List<String>): List<String> =
        mimeTypes.map { it.trim().lowercase() }.filter { it.isNotEmpty() }
}
