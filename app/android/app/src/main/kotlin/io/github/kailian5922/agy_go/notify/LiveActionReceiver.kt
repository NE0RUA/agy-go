package io.github.kailian5922.agy_go.notify

import android.app.RemoteInput
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import io.github.kailian5922.agy_go.phone.PhoneController

/**
 * Handles interactive buttons and inline [RemoteInput] quick replies directly
 * from HyperOS 4 Super Island / Android 16 Live Update notifications.
 */
class LiveActionReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val action = intent.action ?: return
        val appCtx = context.applicationContext ?: context
        val approvalKind = intent.getStringExtra(EXTRA_APPROVAL_KIND).orEmpty()
        val requestId = intent.getStringExtra(EXTRA_REQUEST_ID).orEmpty()
        val sessionId = intent.getStringExtra(EXTRA_SESSION_ID)
        val allowOptionId = intent.getStringExtra(EXTRA_ALLOW_OPTION_ID)
        val denyOptionId = intent.getStringExtra(EXTRA_DENY_OPTION_ID)

        when (action) {
            ACTION_APPROVE, ACTION_DENY -> {
                val approved = action == ACTION_APPROVE
                when {
                    approvalKind == "phone_approval" && requestId.isNotEmpty() -> {
                        PhoneController.get(appCtx).resolveApproval(requestId, approved)
                        LiveActivity.postActionReceipt(
                            context = appCtx,
                            title = "手机操控审批",
                            text = if (approved) "已允许本次手机操作" else "已拒绝手机操作",
                            chip = if (approved) "已允许" else "已拒绝",
                            kind = if (approved) LiveContent.Kind.DONE else LiveContent.Kind.FAILED,
                            timeoutMs = 5_000L,
                        )
                    }
                    approvalKind == "preview_approval" -> {
                        LiveActivity.postActionReceipt(
                            context = appCtx,
                            title = "超级岛授权交互测试",
                            text = if (approved) "已收到「允许一次」指令，授权交互正常" else "已收到「拒绝」指令，授权交互正常",
                            chip = if (approved) "已允许" else "已拒绝",
                            kind = if (approved) LiveContent.Kind.DONE else LiveContent.Kind.FAILED,
                            timeoutMs = 6_000L,
                        )
                    }
                    else -> {
                        LiveActivity.dispatchAction(
                            mapOf(
                                "action" to if (approved) "approve" else "deny",
                                "sessionId" to sessionId,
                                "toolCallId" to requestId,
                                "optionId" to if (approved) allowOptionId else denyOptionId,
                            ),
                        )
                        LiveActivity.postActionReceipt(
                            context = appCtx,
                            title = if (approved) "正在继续执行" else "已拒绝操作",
                            text = if (approved) "已批准，正在继续执行…" else "已拒绝，正在通知模型…",
                            chip = if (approved) "已批准" else "已拒绝",
                            kind = LiveContent.Kind.RUNNING,
                            timeoutMs = 4_000L,
                        )
                    }
                }
            }

            ACTION_STOP -> {
                LiveActivity.dispatchAction(
                    mapOf(
                        "action" to "stop",
                        "sessionId" to sessionId,
                    ),
                )
                LiveActivity.postActionReceipt(
                    context = appCtx,
                    title = "已停止当前任务",
                    text = "已发送停止指令…",
                    chip = "已停止",
                    kind = LiveContent.Kind.DONE,
                    timeoutMs = 4_000L,
                )
            }

            ACTION_REPLY -> {
                val replyText = RemoteInput.getResultsFromIntent(intent)
                    ?.getCharSequence(KEY_REPLY_TEXT)
                    ?.toString()
                    ?.trim()
                if (replyText.isNullOrEmpty()) return
                if (approvalKind == "preview_approval") {
                    LiveActivity.postActionReceipt(
                        context = appCtx,
                        title = "超级岛快捷回复测试",
                        text = "已收到回复：$replyText",
                        chip = "已回复",
                        kind = LiveContent.Kind.DONE,
                        timeoutMs = 6_000L,
                    )
                    return
                }
                LiveActivity.dispatchAction(
                    mapOf(
                        "action" to "reply",
                        "sessionId" to sessionId,
                        "toolCallId" to requestId,
                        "text" to replyText,
                    ),
                )
                LiveActivity.postActionReceipt(
                    context = appCtx,
                    title = "已发送回复",
                    text = "已发送：$replyText",
                    chip = "已回复",
                    kind = LiveContent.Kind.RUNNING,
                    timeoutMs = 4_000L,
                )
            }
        }
    }

    companion object {
        const val ACTION_APPROVE = "io.github.kailian5922.agy_go.live.ACTION_APPROVE"
        const val ACTION_DENY = "io.github.kailian5922.agy_go.live.ACTION_DENY"
        const val ACTION_STOP = "io.github.kailian5922.agy_go.live.ACTION_STOP"
        const val ACTION_REPLY = "io.github.kailian5922.agy_go.live.ACTION_REPLY"

        const val KEY_REPLY_TEXT = "agy_live_reply_text"

        const val EXTRA_APPROVAL_KIND = "approval_kind"
        const val EXTRA_REQUEST_ID = "request_id"
        const val EXTRA_SESSION_ID = "session_id"
        const val EXTRA_ALLOW_OPTION_ID = "allow_option_id"
        const val EXTRA_DENY_OPTION_ID = "deny_option_id"
    }
}
