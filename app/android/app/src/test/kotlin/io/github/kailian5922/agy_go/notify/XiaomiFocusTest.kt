package io.github.kailian5922.agy_go.notify

import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class XiaomiFocusTest {

    @Test
    fun paramCapsUtf8BytesAt3072EvenWithLongDetailText() {
        val hugeDetail = "中文授权详情长文本参数与命令行输出内容 ".repeat(400)
        val content = LiveContent(
            kind = LiveContent.Kind.WAITING,
            title = "等待授权确认：超长标题".repeat(10),
            text = "执行命令 · git status",
            chip = "待确认",
            publicText = "AGY Go 等待你确认操作",
            detailText = hugeDetail,
            approvalKind = "agent_permission",
            requestId = "tc-1",
            canReply = true,
        )
        val raw = XiaomiFocus.param(content)
        val bytes = raw.toByteArray(Charsets.UTF_8).size
        assertTrue("Expected <= ${XiaomiFocus.PARAM_MAX_BYTES} bytes, got $bytes", bytes <= XiaomiFocus.PARAM_MAX_BYTES)

        val root = JSONObject(raw).getJSONObject("param_v2")
        val island = root.getJSONObject("param_island")
        assertEquals(2, island.getInt("islandProperty"))
        assertTrue(island.getBoolean("islandFirstFloat"))
        assertTrue(root.getBoolean("enableFloat"))
    }

    @Test
    fun paramAttachesAllowDenyButtonsForWaitingAndStopForRunning() {
        val waiting = LiveContent(
            kind = LiveContent.Kind.WAITING,
            title = "等待工具确认",
            text = "run_command",
            chip = "待授权",
            publicText = "AGY Go 待确认",
            detailText = "命令：flutter test",
            approvalKind = "agent_permission",
            requestId = "tc-2",
        )
        val waitJson = JSONObject(XiaomiFocus.param(waiting)).getJSONObject("param_v2")
        val waitBtns = waitJson.getJSONArray("textButton")
        assertEquals(2, waitBtns.length())
        assertEquals("允许一次", waitBtns.getJSONObject(0).getString("actionTitle"))
        assertEquals(XiaomiFocus.ACTION_ALLOW_KEY, waitBtns.getJSONObject(0).getString("action"))
        assertEquals("拒绝", waitBtns.getJSONObject(1).getString("actionTitle"))
        assertEquals(XiaomiFocus.ACTION_DENY_KEY, waitBtns.getJSONObject(1).getString("action"))

        val running = LiveContent(
            kind = LiveContent.Kind.RUNNING,
            title = "AGY Go",
            text = "正在生成回复…",
            chip = "回复中",
            publicText = "AGY Go 正在运行",
            canStop = true,
        )
        val runJson = JSONObject(XiaomiFocus.param(running)).getJSONObject("param_v2")
        assertFalse(runJson.getBoolean("enableFloat"))
        val runBtns = runJson.getJSONArray("textButton")
        assertEquals(1, runBtns.length())
        assertEquals("停止", runBtns.getJSONObject(0).getString("actionTitle"))
        assertEquals(XiaomiFocus.ACTION_STOP_KEY, runBtns.getJSONObject(0).getString("action"))
    }

    @Test
    fun fromMapParsesInteractiveFieldsSafely() {
        val parsed = LiveContent.fromMap(
            mapOf(
                "kind" to "waiting",
                "title" to "等待确认",
                "text" to "git diff",
                "detailText" to "完整命令参数",
                "approvalKind" to "agent_permission",
                "requestId" to "tc-99",
                "allowOptionId" to "allow_once",
                "denyOptionId" to "reject_once",
                "canReply" to true,
                "replyHint" to "输入反馈…",
                "canStop" to false,
            ),
        )!!
        assertEquals("完整命令参数", parsed.detailText)
        assertEquals("agent_permission", parsed.approvalKind)
        assertEquals("tc-99", parsed.requestId)
        assertEquals("allow_once", parsed.allowOptionId)
        assertEquals("reject_once", parsed.denyOptionId)
        assertTrue(parsed.canReply)
        assertEquals("输入反馈…", parsed.replyHint)
        assertFalse(parsed.canStop)
    }
}
