# 작업을 비동기로 실행하기

- 원문: Apple, [Executing work asynchronously](https://developer.apple.com/tutorials/instruments/executing-work-asynchronously)
- 열람일: 2026-12-29. 개인 저자·발행일·갱신일은 표시되지 않는다.
- 원문 환경: Xcode 16·iOS 18. 아래 수치는 Apple의 측정 결과이며 로컬 재측정값이 아니다.
- 실습 코드: [ThumbnailView.swift](Instruments-Sandbox/Instruments-Sandbox/4-IdentifyingAHang/Views/ThumbnailView.swift)

## 핵심

[이전 단계](7-ReducingMainThreadWorkByDoingLess.md)의 `LazyHStack`은 초기 작업량을 줄였지만, 개별 썸네일 계산은 여전히 느리다. 이번에는 계산을 `.task`로 옮겨 화면을 먼저 표시한다.

**비동기 실행과 백그라운드 실행은 다르다.** 이 단계에서는 화면 전환은 빨라지지만 계산이 메인 스레드에 남아, 전환 직후 다른 입력이 지연되는 Hang을 확인한다.

## 로컬 프로젝트 설정 변경

튜토리얼의 프로젝트 설정에 맞춰 사용자가 앱 타깃의 **Default Actor Isolation을 MainActor → nonisolated**로 변경했다. [project.pbxproj](Instruments-Sandbox/Instruments-Sandbox.xcodeproj/project.pbxproj)의 Debug·Release 모두 다음 값이다.

```text
SWIFT_DEFAULT_ACTOR_ISOLATION = nonisolated;
```

명시하지 않은 선언에 기본 `MainActor` 격리가 붙지 않도록 하는 설정이다. **이 변경만으로 `.task`의 계산이 백그라운드로 옮겨지지는 않는다.** 로컬의 Approachable Concurrency 설정은 계속 활성화되어 있으며, 이후 비동기 함수의 실행 위치도 별도로 확인해야 한다.

## 1. 개별 썸네일 계산 비용 찾기

1. `LazyHStack` 상태로 **Product > Profile**을 실행하고 Collections 진입을 녹화한다.
2. Hang 구간에서 **Set Inspection Range and Zoom**을 선택한다. 메뉴에 이미 보이면 Option(⌥)을 누를 필요 없다.
3. 개별 `ThumbnailView`의 body 실행 구간으로 범위를 좁히고 **Main Thread → Heaviest Stack Trace**를 확인한다.
4. 이번에는 호출자가 아니라 아래쪽 피호출자를 따라간다.

```text
ThumbnailView.body.getter
  → imageView.getter
    → ImageFile.makeThumbnail(displayScale:)
```

원문은 구형 **View Body**를 사용한다. 현재 도구는 **SwiftUI instrument**이며, 대응 방법은 [이전 문서의 버전 안내](7-ReducingMainThreadWorkByDoingLess.md#버전-주의-view-body-legacy)를 참고한다.

### Source Viewer로 비용 확인

`ThumbnailView.body.getter` 행을 Control(⌃)-click하고 **Open in Source Viewer**를 선택한다. 밑줄이 있는 `imageView`를 누르면 해당 getter로 이동한다.

원문에서는 대부분의 샘플이 `imageView`, 그 안에서도 `makeThumbnail` 호출에 집중된다. 소스상 body 한 번에 각각 한 번씩 호출하므로, 개별 body 실행 시간인 **약 40~50ms 대부분이 썸네일 계산 비용**이라고 판단한다. 줄별 샘플 수는 호출 횟수가 아니다.

출처: [개별 계산 분석](https://developer.apple.com/tutorials/instruments/executing-work-asynchronously#Analyze-work-for-a-single-thumbnail-computation) · [Source Viewer 분석](https://developer.apple.com/tutorials/instruments/executing-work-asynchronously#Analyze-execution-behavior-using-Source-Viewer).

## 2. 결과를 State에 보관하고 task에서 계산하기

로컬 코드에는 다음 변경이 적용되어 있다.

| 변경 | 역할 |
| --- | --- |
| `@State private var loadedThumbnail: Image?` | 결과 보관. `nil`이면 로딩 중 |
| `@ViewBuilder var content: some View` | 결과가 있으면 이미지, 없으면 `ProgressView` 표시 |
| `.task(id: displayScale)` | 뷰 표시 시 계산 시작, 배율 변경 시 다시 실행 |

핵심 부분은 다음과 같다. 전체 구현은 위 실습 코드 링크를 참고한다.

```swift
content
    .task(id: displayScale) {
        guard let thumbnail = imageFile.makeThumbnail(displayScale: displayScale) else {
            loadedThumbnail = Image(systemName: "x.square")
            return
        }
        loadedThumbnail = Image(uiImage: thumbnail)
    }
```

결과를 State에 넣으면 body가 다시 평가되어 로딩 표시가 이미지로 바뀐다. `resizable` 같은 이미지 전용 modifier는 이미지 분기에 적용하고, 로딩 표시에는 썸네일 크기의 프레임을 준다.

`displayScale`을 id로 전달하는 이유는 배율을 task 내부에서 읽기만 해서는 변경 시 재실행되지 않기 때문이다. SwiftUI는 뷰가 사라지면 task를 취소하지만, 동기 계산 자체가 즉시 중단된다는 뜻은 아니다.

출처: [Use the task modifier to do work asynchronously](https://developer.apple.com/tutorials/instruments/executing-work-asynchronously#Use-the-task-modifier-to-do-work-asynchronously).

## 3. 화면은 빨리 뜨지만 Hang은 남는다

수정 후 다시 Profile하고 **Collections를 누른 직후 List를 눌러 본다.** 원문에서는 Collections와 로딩 표시가 바로 나오지만, List 전환은 썸네일 계산이 끝날 때까지 **1~2초 지연**된다. 초기 전환 뒤에 발생하는 **비동기 Hang(asynchronous hang)**이다.

| 원문 측정 | 의미 |
| --- | --- |
| body 개별 약 3µs, 합계 0.3ms 미만 | 무거운 계산이 body의 직접 실행 경로에서 빠짐 |
| body 총 92회, 초기 구간 42회 | 로딩·완료 상태 전환과 추가 뷰 배치로 평가 횟수 증가 |
| Main Thread에 `makeThumbnail` 비용 집중 | 계산이 백그라운드로 이동한 것은 아님 |

처음에는 정사각형 로딩 표시가 들어가고, 완료 후 이미지마다 너비가 달라진다. 이 재배치로 화면에 필요한 항목 수가 달라지므로 총횟수를 단순히 이전의 38회 × 2로 예상할 수 없다. 원문은 남은 일부 차이에 대해서는 프리페치 가능성을 제시하며 확정하지 않는다.

출처: [비동기 실행 후 측정](https://developer.apple.com/tutorials/instruments/executing-work-asynchronously#Profile-with-asynchronous-execution) · [비동기 Hang 재현](https://developer.apple.com/tutorials/instruments/executing-work-asynchronously#Experience-an-asynchronous-hang).

### 로컬 실행 결과

ProgressView가 회전하지 않았고, 변경 전과 체감상 비슷했다. `.task` 안의 동기 계산이 메인 스레드를 점유했을 가능성이 있으며, 정확한 원인은 Instruments로 확인해야 한다.

## 4. 호출 스택으로 실행 위치 확인하기

Hang 범위와 **Main Thread**를 선택하고 Heaviest Stack Trace를 다시 본다.

<img src="Assets/8-ExecutingWorkAsynchronously/1-main-thread-thumbnail@2x.png" alt="비동기 변경 후에도 메인 스레드에 남은 makeThumbnail 호출" width="600" />

`closure #1 of ThumbnailView.body.getter`는 **body 안에 선언된 task 클로저**를 뜻한다. body getter 자체가 오래 실행되는 것과 구분한다.

<img src="Assets/8-ExecutingWorkAsynchronously/2-task-call-stack@2x.png" alt="completeTaskWithClosure에서 시작하는 Swift concurrency Task 호출 스택" width="600" />

스택 시작이 `completeTaskWithClosure()`로 바뀌었으므로 Swift concurrency Task로 실행되는 것은 맞다. 하지만 **메인 스레드 트랙에서 관측되므로 백그라운드 실행은 아니다.** `.task`로 감쌌다는 사실만으로 실행 위치를 판단하지 않는다.

출처: [Investigate an asynchronous hang](https://developer.apple.com/tutorials/instruments/executing-work-asynchronously#Investigate-an-asynchronous-hang).

## 다음 단계

[Understanding synchronous and asynchronous hangs](https://developer.apple.com/tutorials/instruments/understanding-synchronous-and-asynchronous-hangs)에서 두 Hang의 차이를 정리한 뒤, 실제 백그라운드 실행을 확인하는 단계로 이어진다. 이번 변경은 Hang의 최종 해결이 아니다.

이미지: Apple 원문 라이트 모드 2배율 화면 2개. 저작권은 Apple에 있다.

[이전: 메인 스레드 작업량 줄이기](7-ReducingMainThreadWorkByDoingLess.md) · [Instruments 로드맵](README.md)
