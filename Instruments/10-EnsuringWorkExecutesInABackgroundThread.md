# 백그라운드에서 실행되는지 확인하기

- 원문: Apple, [Ensuring work executes on a background thread](https://developer.apple.com/tutorials/instruments/ensuring-work-executes-in-a-background-thread)
- 열람일: 2027-01-02. 개인 저자·발행일·갱신일은 표시되지 않는다.
- 원문 환경: Xcode 16·iOS 18. 아래 원문 측정과 로컬 관찰을 구분한다.
- 실습 코드: [ImageFile.swift](Instruments-Sandbox/Instruments-Sandbox/4-IdentifyingAHang/Model/ImageFile.swift) · [ThumbnailView.swift](Instruments-Sandbox/Instruments-Sandbox/4-IdentifyingAHang/Views/ThumbnailView.swift)
- 범위: Apple 원문, 로컬 개선 코드와 Instruments 측정 결과를 정리했다. 문서 작성 중 빌드·재측정은 수행하지 않았다.

## 핵심

[이전 단계](9-UnderstandingSynchronousAndAsynchronousHangs.md)의 문제는 작업을 비동기로 예약했어도 썸네일 계산이 메인 스레드를 차지한다는 점이었다. 이번에는 Swift Tasks로 Task의 실제 실행 위치를 추적하고, 계산을 MainActor 밖으로 옮긴 뒤 다시 확인한다.

**로컬에서는 원문의 `async`·`await` 변경에 더해 `@concurrent`가 필요했다.** 이 차이는 Swift의 비동기 함수 실행 규칙과 프로젝트 설정을 함께 봐야 이해할 수 있다.

## 1. Swift Tasks로 실행 구간 추적하기

1. **+ Instrument**에서 `Swift Concurrency`를 검색하고 **Swift Tasks**를 추가한다.
2. 새로 녹화하면서 Collections 진입을 재현한다. 기존 기록에 Task 계측 정보를 소급해서 추가할 수는 없다.
3. 조사할 구간을 확대하고 앱 프로세스의 스레드 트랙을 펼친다.
4. **Main Thread → Thread 옆 아래 화살표**에서 `CPU Usage`와 `Task State`를 선택한다. 원문에서는 Command(⌘) 또는 Shift(⇧)를 누르면서 추가 선택해 두 그래프를 함께 표시한다.

CPU Usage는 스레드의 CPU 활동을, Task State의 구간은 Task가 중단 없이 실행되는 범위를 보여 준다. `await`에서 Task가 중단될 수 있으며, 재개 시 같은 스레드 또는 다른 스레드에서 실행될 수 있다. **`await`가 있을 때마다 반드시 중단되거나 스레드가 바뀌는 것은 아니다.**

출처: [Investigate task execution behavior](https://developer.apple.com/tutorials/instruments/ensuring-work-executes-in-a-background-thread#Investigate-task-execution-behavior).

### 개별 Task를 타임라인에 고정하기

1. Main Thread의 Task 실행 구간을 Control(⌃)-click → **Show in Task Execution Intervals**를 선택한다.
2. 아래 표의 **Swift Task** 열에서 Task 이름을 Control(⌃)-click → **Pin Swift Task in Timeline**을 선택한다.
3. 아래에 고정된 해당 Task 트랙을 선택한다.

스레드 트랙은 **한 스레드에서 실행된 여러 Task**를 보여 주고, 개별 Task 트랙은 **스레드를 옮겨 다닐 수 있는 한 Task의 수명**을 보여 준다. 같은 이름의 `.task`가 여러 개이므로 이름뿐 아니라 Task 식별자와 소스 위치도 확인한다.

원문에서는 아래 상세 영역에 **Narrative**가 표시된다. Task 생성·중단·실행의 순서, 시간, 실행 스레드를 문장 형태로 설명하는 화면이다.

<img src="Assets/10-EnsuringWorkExecutesInABackgroundThread/1-task-narrative@2x.png" alt="Apple 원문에서 개별 Task의 생성과 중단, 메인 스레드 실행을 보여 주는 Narrative" width="600" />

원문 예제는 생성 약 2ms, worker thread에서 짧은 실행, 약 60ms 중단, 메인 스레드에서 약 40ms 실행을 관찰한다. 이 수치는 로컬 측정값이 아니다.

출처: [Investigate an individual task’s execution](https://developer.apple.com/tutorials/instruments/ensuring-work-executes-in-a-background-thread#Investigate-an-individual-tasks-execution).

## 2. task 안의 계산이 메인 스레드에 남은 이유

원문은 SwiftUI `body`의 MainActor 격리와 `.task` 클로저가 주변 actor 문맥을 상속한다는 점을 연결한다. 그 안에서 동기 `makeThumbnail`을 호출하면 계산도 호출 위치인 MainActor에서 수행된다. **MainActor에 묶인 실행 구간은 메인 스레드에서 실행해야 한다.**

원문의 해결은 actor에 격리되지 않은 `makeThumbnail`을 `async`로 만들고, 호출부에 `await`를 붙이는 것이다. 원문 환경에서는 이러한 `nonisolated async` 함수가 generic executor에서 실행되므로 무거운 계산이 메인 스레드를 벗어난다.

하지만 이 규칙을 모든 Swift 버전과 설정에 그대로 적용하면 안 된다.

## 3. 로컬 환경에서 async만으로는 부족했던 이유

로컬에서는 **`async`·`await`만 적용했을 때 계산이 메인 스레드에 남았고, `@concurrent`를 추가해 실행 위치를 변경했다.** 앱 타깃의 Debug·Release 설정은 다음과 같다.

```text
SWIFT_DEFAULT_ACTOR_ISOLATION = nonisolated;
SWIFT_APPROACHABLE_CONCURRENCY = YES;
SWIFT_VERSION = 5.0;
```

`SWIFT_VERSION = 5.0`은 언어 모드 설정이지, 실제 컴파일러가 Swift 5라는 의미는 아니다.

Swift 6.2에서 도입된 **NonisolatedNonsendingByDefault** 기능은 `nonisolated async` 함수가 기본적으로 호출자의 actor에서 실행되도록 바꾼다. Xcode의 **Approachable Concurrency**는 이 기능을 활성화하는 설정 묶음이다. 따라서 MainActor에서 호출하면 `async` 함수도 MainActor에 남을 수 있다.

| 항목 | 결정하는 내용 |
| --- | --- |
| Default Actor Isolation = nonisolated | 격리를 명시하지 않은 선언에 기본 MainActor 격리를 붙이지 않음 |
| NonisolatedNonsendingByDefault | nonisolated async 함수가 기본적으로 호출자의 actor에서 실행되도록 함 |
| `@concurrent` | async 함수가 호출자의 actor를 벗어나 실행되도록 명시함 |

**Default Actor Isolation과 Approachable Concurrency는 별개 설정이다.** 전자를 `nonisolated`로 바꿔도 후자의 호출자 actor 실행 규칙이 없어지지는 않는다. 또한 `nonisolated`라는 말 자체가 항상 백그라운드 실행을 보장하지 않는다.

이 설명은 원문 이후 Swift 변경 사항을 보충한 것이다. 근거: [SE-0461](https://github.com/swiftlang/swift-evolution/blob/main/proposals/0461-async-function-isolation.md) · [Swift 공식 진단 문서](https://docs.swift.org/latest/documentation/diagnostics/nonisolated-nonsending-by-default/) · [Swift Forums의 설정 설명](https://forums.swift.org/t/nonisolated-async-function-in-swift-6-2/80629). 실제 빌드 명령의 feature flag는 이번 문서 작성에서 별도로 수집하지 않았다.

### 현재 로컬 구현

개선한 함수의 핵심은 다음과 같다. 원문에 추가한 `@concurrent`가 계산의 실행 의도를 명확히 한다.

```swift
@concurrent
func makeThumbnail(displayScale: CGFloat) async -> UIImage? {
    guard let image else { return nil }
    let thumbnailSize = thumbnailSize(for: image.size, displayScale: displayScale)
    return image.preparingThumbnail(of: thumbnailSize)
}
```

호출부는 기존 SwiftUI `.task` 안에서 결과를 기다린다.

```swift
.task(id: displayScale) {
    guard let thumbnail = await imageFile.makeThumbnail(displayScale: displayScale) else {
        loadedThumbnail = Image(systemName: "x.square")
        return
    }
    loadedThumbnail = Image(uiImage: thumbnail)
}
```

무거운 계산은 `@concurrent` 함수에서 수행하고, 결과를 받은 클로저는 자신의 MainActor 문맥에서 `loadedThumbnail`을 갱신한다. 새 Task를 별도로 만드는 변경이 아니라 **같은 Task 안에서 함수의 실행 문맥을 바꾸는 변경**이다. 특정 worker thread나 CPU 코어를 고정하는 의미는 아니다.

## 4. 변경 후 다시 확인할 것

코드가 바뀌었으므로 **Xcode → Product > Profile**로 다시 빌드·설치한 뒤 새로 녹화한다. Collections 진입뿐 아니라 로딩 도중 입력과 가로 스크롤도 확인한다.

| 확인 지점 | 원문의 개선 후 관찰 |
| --- | --- |
| Hangs | Hang이 보고되지 않음 |
| 스레드별 활동 | 메인 스레드의 계산 구간은 짧고, 여러 worker thread에서 썸네일을 병렬 계산 |
| 개별 Task | 메인 스레드에서 1ms 미만 실행 후 중단, worker thread에서 계산, 결과 반영 시 메인 스레드에서 짧게 실행 |
| 전체 썸네일 로딩 범위 | 약 700ms로 단축 |
| 프로세스 CPU 사용 | 약 500%까지 올라가도 같은 시점의 메인 스레드 사용은 낮음 |

모두 Apple 예제의 측정이며 로컬 성능 보장값이 아니다. CPU 사용률 100%를 넘는 값은 여러 코어의 활동을 합친 값으로 해석한다. 비동기 예약만 하던 이전 버전은 MainActor에서 계산을 직렬 실행했지만, 개선 후에는 여러 썸네일 계산이 병렬로 진행될 수 있다.

<img src="Assets/10-EnsuringWorkExecutesInABackgroundThread/2-main-thread-after@2x.png" alt="Apple 원문에서 계산 전후 메인 스레드의 짧은 실행과 worker thread 실행을 확인하는 화면" width="600" />

출처: [Verify that the tasks execute as expected](https://developer.apple.com/tutorials/instruments/ensuring-work-executes-in-a-background-thread#Verify-that-the-tasks-execute-as-expected).

### 로컬 측정 결과

**여러 worker thread에서 썸네일 Task가 같은 시간대에 병렬로 실행되며, 해당 기록에서 Hang은 보고되지 않았다.**

<img src="Assets/10-EnsuringWorkExecutesInABackgroundThread/3-local-parallel-tasks.png" alt="여러 worker thread의 썸네일 Task 실행 구간이 겹치고 Hangs가 No Data로 표시된 로컬 측정" width="600" />

| 확인 항목 | Run 17에서 관찰한 결과 |
| --- | --- |
| worker thread | `0x28f1177`, `0x28f1178`, `0x28f117a`, `0x28f117b`, `0x28f117c`, `0x28f117e` 등 여러 스레드에서 `ThumbnailView`의 Task가 실행됨 |
| 병렬 실행 | 약 2.24~2.74초에 여러 스레드의 Task 실행 구간과 CPU 활동이 겹침 |
| Main Thread | worker thread의 지속적인 계산과 달리 짧은 CPU 활동과 Task 구간이 간헐적으로 나타남 |
| Hangs | `No Data`로 표시되며 Hang 구간이 보고되지 않음 |
| View Body의 앱 모듈 집계 | 선택 범위에서 90회, 누적 259.25µs, 평균 2.88µs |

이 결과는 썸네일 계산이 메인 스레드에 직렬로 몰려 있던 이전 상태에서 벗어나 **여러 worker thread로 분산되어 병렬 처리되는 것**을 보여 준다. View Body의 시간은 body 평가 비용이며, 백그라운드 썸네일 계산 전체의 소요 시간은 아니다. Hangs의 `No Data`는 해당 기록과 설정에서 Hang이 검출되지 않았다는 의미다.

이미지: Apple 원문 라이트 모드 2배율 화면 2개(저작권 Apple), 로컬 Instruments 측정 화면 1개.

[이전: 동기·비동기 Hang 이해하기](9-UnderstandingSynchronousAndAsynchronousHangs.md) · [Instruments 로드맵](README.md)
