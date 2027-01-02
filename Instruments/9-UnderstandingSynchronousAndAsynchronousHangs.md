# 동기·비동기 Hang 이해하기

- 원문: Apple, [Understanding synchronous and asynchronous hangs](https://developer.apple.com/tutorials/instruments/understanding-synchronous-and-asynchronous-hangs)
- 열람일: 2027-01-02. 개인 저자·발행일·갱신일은 표시되지 않는다.
- 범위: Apple의 공개 튜토리얼 JSON 본문과 원본 도표를 확인한 한국어 학습 노트다. 이번 문서 작성에서는 앱을 실행하거나 새로 측정하지 않았다.

## 핵심

**화면이 먼저 표시되어도 메인 스레드가 계속 바쁘면 다음 입력은 처리할 수 없다.** [이전 단계](8-ExecutingWorkAsynchronously.md)의 `.task` 변경은 Collections 전환 뒤로 썸네일 계산을 미뤘다. 전환은 빨라졌지만 계산이 메인 스레드에 남아, 직후의 탭 전환이나 스크롤을 지연시킨다.

Hangs instrument는 실제 입력 유무와 관계없이 메인 스레드의 긴 무응답 구간을 찾는다. 따라서 표시된 구간은 **사용자 상호작용을 지연시킬 수 있는 잠재적 Hang**으로 읽어야 한다.

## 1. 동기·비동기는 사용자 입력과의 관계다

| 구분 | 사용자에게 드러나는 방식 | 이번 샘플의 예 |
| --- | --- | --- |
| 동기 Hang(synchronous hang) | 입력을 직접 처리하는 과정이 오래 걸려 응답이 늦음 | Collections를 눌렀는데 썸네일 계산 때문에 화면 전환을 기다림 |
| 비동기 Hang(asynchronous hang) | 앞서 예약되었거나 다른 경로에서 들어온 작업이 메인 스레드를 차지해 이후 입력을 지연시킴 | Collections는 먼저 표시되지만 뒤이어 실행되는 썸네일 계산 중 스크롤할 수 없음 |

이 비교는 이전 단계의 전후 동작을 연결해 정리한 것이다. **비동기 Hang이라는 이름이 백그라운드 스레드에서 발생한 Hang을 뜻하지는 않는다.** 원문은 현재 상호작용과 직접 연결되지 않은 메인 스레드 무응답을 설명한다. 흔한 원인은 메인 스레드에 비동기로 예약한 작업이며, 이전 입력으로 예약한 계산이나 네트워크에서 들어온 작업을 메인 스레드에서 무겁게 처리하는 경우가 포함된다.

출처: [Synchronous and asynchronous hangs](https://developer.apple.com/tutorials/instruments/understanding-synchronous-and-asynchronous-hangs#Synchronous-and-asynchronous-hangs).

### 화면 전환 직후의 스크롤로 확인하기

원문은 다음 실험을 제안한다.

1. App Switcher에서 앱을 위로 쓸어 올려 종료한 뒤 다시 실행한다.
2. **Collections** 탭을 누른다.
3. 로딩 표시가 보이는 동안 곧바로 위로 쓸어 올려 스크롤한다.
4. 썸네일 계산이 끝나기 전에도 스크롤에 반응하는지 확인한다.

원문에서는 이 구간에 스크롤할 수 없다. 전환 후 아무 입력도 하지 않으면 멈춤을 놓칠 수 있지만, 그동안 앱이 입력에 응답할 수 있다는 뜻은 아니다.

이전 문서의 [로컬 실행 결과](8-ExecutingWorkAsynchronously.md#로컬-실행-결과)에서도 `.task`의 썸네일 계산이 메인 스레드를 점유하는 것을 확인했다. 이는 이전 측정 기록이며, 위 스크롤 실험을 이번에 새로 수행한 결과는 아니다.

## 2. Hangs 표시와 사용자가 느낀 지연은 다르다

원문의 Time Profiler 템플릿에서는 Hangs instrument가 **설정된 250ms 임계값을 넘는 메인 스레드 무응답**을 보고한다. 실제 입력이 그 구간에 들어왔는지는 보고 조건이 아니다. 설치된 버전과 녹화 설정에서는 Reporting Threshold를 별도로 확인한다.

<img src="Assets/9-UnderstandingSynchronousAndAsynchronousHangs/1-potential-hangs@2x.png" alt="메인 스레드의 Hang 도중 입력 B가 들어오면 Hang 종료까지 대기하고 B 처리 후 응답을 받는 관계" width="600" />

도표에서는 입력 A의 처리가 끝난 뒤 메인 스레드에 긴 작업이 실행되고, 그 도중 입력 B가 들어온다. B는 긴 작업이 끝나야 처리를 시작할 수 있다.

| 도표의 구간 | 의미 |
| --- | --- |
| Hang reported by Instruments | 도구가 감지한 메인 스레드 무응답 구간 |
| Delay before main thread handles user interaction | 입력 B가 들어온 뒤 메인 스레드가 B 처리를 시작하기까지의 대기 |
| Perceived Delay | 입력 B부터 B 처리가 끝날 때까지 사용자가 기다리는 시간 |

도표를 읽으면 **Hang 전체 길이를 특정 입력의 체감 지연으로 그대로 볼 수 없음**을 알 수 있다. 입력이 Hang 중간에 들어오면 남은 작업을 기다리고, 이후 입력 자체를 처리하는 시간도 필요하다. 입력이 없었다면 도구에는 Hang이 표시되어도 사용자는 그 멈춤을 직접 경험하지 않을 수 있다.

출처: [Instruments reports potential hangs](https://developer.apple.com/tutorials/instruments/understanding-synchronous-and-asynchronous-hangs#Instruments-reports-potential-hangs). 감지 원리의 추가 참고 자료로 원문은 [Understanding hangs in your app](https://developer.apple.com/documentation/xcode/understanding-hangs-in-your-app)을 연결한다.

## 3. 덜 눈에 띄는 Hang도 개선해야 한다

표시된 구간이 실제 사용 중 상호작용과 겹칠 수 있는지 판단해야 한다. 다만 사용자의 다음 입력 시점과 비동기 작업의 실제 실행 시점을 정확히 예측할 수 없으므로, 원문은 **비동기 Hang도 포함해 모든 Hang을 해결하려고 노력할 것**을 권한다.

이번 샘플에서 확인할 것은 첫 화면의 표시 속도와 전환 직후의 응답성이다. 화면이 빨리 나온다는 관찰만으로 개선이 끝났다고 판단하지 않고, 로딩 중 탭 전환·스크롤과 메인 스레드의 작업을 함께 확인한다.

## 다음 단계

[백그라운드에서 실행되는지 확인하기](10-EnsuringWorkExecutesInABackgroundThread.md)에서는 썸네일 계산이 실제로 메인 스레드 밖에서 실행되도록 변경하고 실행 위치를 검증한다. 이번 단계는 코드를 추가로 바꾸는 실습보다, 이전 변경에 남아 있는 Hang을 해석하는 개념 정리다.

이미지: Apple 원문의 라이트 모드 2배율 도표 1개를 로컬에 저장했다. 저작권은 Apple에 있다.

[이전: 작업을 비동기로 실행하기](8-ExecutingWorkAsynchronously.md) · [다음: 백그라운드 실행 확인](10-EnsuringWorkExecutesInABackgroundThread.md) · [Instruments 로드맵](README.md)
