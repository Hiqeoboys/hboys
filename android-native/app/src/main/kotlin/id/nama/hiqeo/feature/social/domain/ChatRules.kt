package id.nama.hiqeo.feature.social.domain

import id.nama.hiqeo.core.network.dto.CommunityMemberDto

/** Port `resolveCommunitySenderName`: nama tampilan, nama lengkap, username tanpa `@`, prefiks email, lalu "Pendaki". */
fun resolveCommunitySenderName(displayName: String? = null, fullName: String? = null, username: String? = null, email: String? = null): String {
    displayName?.trim()?.takeIf { it.isNotEmpty() }?.let { return it }
    fullName?.trim()?.takeIf { it.isNotEmpty() }?.let { return it }
    username?.trim()?.trimStart('@')?.takeIf { it.isNotEmpty() }?.let { return it }
    email?.trim()?.takeIf { '@' in it }?.substringBefore('@')?.trim()?.takeIf { it.isNotEmpty() }?.let { return it }
    return "Pendaki"
}

/** Token `@kueri` yang sedang diketik di posisi kursor: [start] menunjuk ke `@`, [end] ke kursor. */
data class MentionQuery(val start: Int, val end: Int, val query: String)

/** Port `extractActiveMentionQuery`: `@` harus di awal teks atau setelah spasi, dan kueri tanpa spasi. */
fun activeMentionQuery(text: String, cursor: Int): MentionQuery? {
    if (cursor <= 0 || cursor > text.length) return null
    var i = cursor - 1
    while (i >= 0) {
        val ch = text[i]
        if (ch == '@') {
            if (i > 0 && !text[i - 1].isWhitespace()) return null
            return MentionQuery(i, cursor, text.substring(i + 1, cursor).lowercase())
        }
        if (ch.isWhitespace()) return null
        i--
    }
    return null
}

/** Port `filterMentionCandidates`: cocok username/nama, tanpa diri sendiri dan [excludeUsernames] (huruf kecil), unik, maks [limit]. */
fun mentionCandidates(
    members: List<CommunityMemberDto>,
    query: String,
    excludeUserId: String?,
    limit: Int = 6,
    excludeUsernames: Set<String> = emptySet(),
): List<CommunityMemberDto> {
    val q = query.trim().trimStart('@').lowercase()
    return members.asSequence()
        .filter { it.userId.isNotEmpty() && it.userId != excludeUserId && !it.username?.trim()?.trimStart('@').isNullOrEmpty() }
        .filter { it.username!!.trim().trimStart('@').lowercase() !in excludeUsernames }
        .distinctBy { it.userId }
        .filter { q.isEmpty() || it.username!!.trimStart('@').lowercase().contains(q) || it.fullName.orEmpty().lowercase().contains(q) }
        .take(limit)
        .toList()
}

private val MENTION = Regex("(?:^|\\s)@([A-Za-z0-9_.]{2,32})")

/** Port `resolveMentionedUserIds`: id unik anggota yang disebut `@username` di [text] (server memotong di 20). */
fun resolveMentionedUserIds(text: String, members: List<CommunityMemberDto>): List<String> {
    if (text.isBlank()) return emptyList()
    val byUsername = members.mapNotNull { m -> m.username?.trim()?.trimStart('@')?.lowercase()?.takeIf { it.isNotEmpty() }?.let { it to m.userId } }.toMap()
    return MENTION.findAll(text).mapNotNull { byUsername[it.groupValues[1].lowercase()] }.distinct().take(20).toList()
}

private val FINISHED_MENTION = Regex("(?:^|\\s)(@([A-Za-z0-9_.]{2,32}))(?=$|[\\s.,!?;:)\\]])")

/** Port `extractMentionedUsernames`: username (huruf kecil) yang sudah disebut, kecuali token yang dimulai di [excludeStart]. */
fun mentionedUsernames(text: String, excludeStart: Int? = null): Set<String> =
    FINISHED_MENTION.findAll(text).filter { it.groups[1]!!.range.first != excludeStart }.map { it.groupValues[2].lowercase() }.toSet()

/**
 * Port `sanitizeComposerMentionInput`: buang `@username` kedua dan seterusnya beserta satu spasi tetangganya, kecuali
 * token yang sedang diketik di [cursor]. Hasilnya teks baru dan posisi kursornya.
 */
fun dropDuplicateMentions(text: String, cursor: Int): Pair<String, Int> {
    val typing = activeMentionQuery(text, cursor)?.start
    val seen = HashSet<String>()
    val out = StringBuilder()
    var read = 0
    var newCursor = cursor
    for (match in FINISHED_MENTION.findAll(text)) {
        val token = match.groups[1]!!.range
        if (token.first == typing || seen.add(match.groupValues[2].lowercase())) continue
        var start = token.first
        var end = token.last + 1
        if (end < text.length && text[end] == ' ') end++ else if (start > read && text[start - 1] == ' ') start--
        out.append(text, read, start)
        if (cursor >= end) newCursor -= end - start else if (cursor > start) newCursor -= cursor - start
        read = end
    }
    if (read == 0) return text to cursor
    out.append(text, read, text.length)
    return out.toString() to newCursor.coerceIn(0, out.length)
}

private val MENTION_TOKEN = Regex("(^|\\s)(@[A-Za-z0-9_.]{2,32})")

/** Port `buildHighlightedMentionSpans`: rentang setiap token `@username` di [text] (tanpa cek keanggotaan). */
fun mentionRanges(text: String): List<IntRange> = MENTION_TOKEN.findAll(text).map { it.groups[2]!!.range }.toList()
