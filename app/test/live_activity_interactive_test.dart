import 'dart:async';

import 'package:acp_client/acp_client.dart';
import 'package:agy_go/state/chat_state.dart';
import 'package:agy_go/state/live_activity_state.dart';
import 'package:agy_go/state/phone_state.dart';
import 'package:agy_go/state/settings_state.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _InteractiveFakeLiveChannel extends LiveActivityChannel {
  final List<LiveActivityPush> pushes = [];
  final StreamController<Map<String, Object?>> actionsController =
      StreamController<Map<String, Object?>>.broadcast();
  bool approvalPreviewCalled = false;

  @override
  Stream<Map<String, Object?>> get liveActionsStream =>
      actionsController.stream;

  @override
  Future<void> push(LiveActivityPush data) async {
    pushes.add(data);
  }

  @override
  Future<bool> previewApproval({required int accentColor}) async {
    approvalPreviewCalled = true;
    return true;
  }

  Future<void> close() => actionsController.close();
}

void main() {
  setUp(() {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({});
  });

  group('Super Island interactive payload & bridge', () {
    const idlePhone = PhoneControlState();
    const settings = AppSettings();

    test('populates agent_permission approval fields, options, and reply capability', () {
      final completer = Completer<AcpPermissionOutcome>();
      final pending = PendingPermission(
        id: 'perm-42',
        request: const AcpPermissionRequest(
          sessionId: 'sess-1',
          toolCall: AcpToolCall(
            toolCallId: 'tc-run-1',
            name: 'run_command',
            title: 'Run flutter test',
            kind: AcpToolKind.execute,
            rawInput: {'CommandLine': 'flutter test --reporter compact'},
          ),
          options: [
            AcpPermissionOption(
              optionId: 'allow_once',
              name: '允许一次',
              kind: AcpPermissionOptionKind.allowOnce,
            ),
            AcpPermissionOption(
              optionId: 'reject_once',
              name: '拒绝',
              kind: AcpPermissionOptionKind.rejectOnce,
            ),
          ],
        ),
        completer: completer,
      );

      final payload = deriveLiveActivity(
        chat: ChatState(
          sessionId: 'sess-1',
          pendingPermissions: [pending],
        ),
        phone: idlePhone,
        sessionTitle: '性能优化',
        settings: settings,
        foreground: false,
      );

      expect(payload, isNotNull);
      expect(payload!.kind, LiveActivityKind.waiting);
      expect(payload.approvalKind, 'agent_permission');
      expect(payload.requestId, 'tc-run-1');
      expect(payload.allowOptionId, 'allow_once');
      expect(payload.denyOptionId, 'reject_once');
      expect(payload.canReply, isTrue);
      expect(payload.detailText, contains('flutter test'));

      final wire = payload.toMap();
      expect(wire['approvalKind'], 'agent_permission');
      expect(wire['requestId'], 'tc-run-1');
      expect(wire['allowOptionId'], 'allow_once');
      expect(wire['denyOptionId'], 'reject_once');
      expect(wire['canReply'], isTrue);
    });

    test('populates phone_approval without reply and running state with stop + reply', () {
      final phonePayload = deriveLiveActivity(
        chat: const ChatState(sessionId: 'sess-1', isSending: true),
        phone: const PhoneControlState(
          pendingApprovals: [
            PhoneApprovalPrompt(
              id: 'pa-9',
              tool: 'phone_tap',
              summary: '点击允许安装按钮',
              reason: '敏感操作需确认',
              riskLevel: 'sensitive',
            ),
          ],
        ),
        sessionTitle: '测试',
        settings: settings,
        foreground: false,
      );
      expect(phonePayload?.approvalKind, 'phone_approval');
      expect(phonePayload?.requestId, 'pa-9');
      expect(phonePayload?.canReply, isFalse);
      expect(phonePayload?.canStop, isFalse);

      final runningPayload = deriveLiveActivity(
        chat: const ChatState(
          sessionId: 'sess-1',
          isSending: true,
          livePhase: TurnLivePhase.responding,
        ),
        phone: idlePhone,
        sessionTitle: '测试',
        settings: settings,
        foreground: true,
      );
      expect(runningPayload?.kind, LiveActivityKind.running);
      expect(runningPayload?.canStop, isTrue);
      expect(runningPayload?.canReply, isTrue);
    });

    test('bridge routes liveActionsStream stop action safely without crashing when idle', () async {
      final fakeChannel = _InteractiveFakeLiveChannel();
      final container = ProviderContainer(
        overrides: [
          liveActivityChannelProvider.overrideWithValue(fakeChannel),
        ],
      );
      addTearDown(() async {
        container.dispose();
        await fakeChannel.close();
      });

      container.read(liveActivityBridgeProvider);
      fakeChannel.actionsController.add({
        'action': 'stop',
        'sessionId': 'missing-session',
      });
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(fakeChannel.pushes, isNotEmpty);
    });
  });
}
