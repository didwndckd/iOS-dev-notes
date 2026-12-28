# 메인 스레드 작업량 줄이기

- 원문: Apple, [Reducing main thread work by doing less](https://developer.apple.com/tutorials/instruments/reducing-main-thread-work-by-doing-less)
- 열람일: 2026-12-28. 개인 저자·발행일·갱신일은 표시되지 않는다.
- 범위: Apple의 공개 튜토리얼 JSON 본문을 대조한 한국어 학습 노트다. 예제 환경은 Xcode 16·iOS 18이며, 수치는 원문의 측정 결과다. 로컬 Instruments 재측정은 수행하지 않았다.
- 실습 코드: [4-IdentifyingAHang](Instruments-Sandbox/Instruments-Sandbox/4-IdentifyingAHang/). 현재 로컬 코드에는 이미 `LazyHStack`이 적용되어 있으며, 이 문서 작성에서는 코드를 수정하지 않았다.

## 핵심 원리

[이전 단계](6-DeterminingExecutionFrequency.md)에서 누적 CPU 시간과 실행 횟수를 구분했다면, 이번에는 **SwiftUI View Body instrument로 실제 `body` 실행 횟수를 측정**한다. 화면 밖 썸네일까지 한꺼번에 계산한다는 사실을 확인하고, `HStack`을 `LazyHStack`으로 바꿔 초기 작업량을 줄인다.

하지만 지연 평가(lazy evaluation)는 계산 자체를 빠르게 만드는 방법이 아니다. 나중에 필요한 항목의 계산은 그 시점에 다시 발생한다. 초기 Hang이 짧아져도 스크롤 중 끊김인 **Hitch**가 생길 수 있으므로, 화면 진입과 이후 상호작용을 함께 검증해야 한다.

## 버전 주의: View Body (Legacy)

**View Body는 Xcode 26부터 deprecated**이며, 대체 도구는 **SwiftUI instrument**다. 아래 원문 절차와 이미지는 구형 View Body 기준이다.

현재 환경에서는 **Product > Profile → SwiftUI 템플릿**으로 새로 녹화하고 다음을 확인한다.

| 확인할 내용 | 새 도구에서 볼 곳 |
| --- | --- |
| `ThumbnailView.body` 실행 횟수 | 구간 선택 → **Summary: All Updates** → 해당 뷰의 body 업데이트 횟수 |
| 오래 걸리는 실행 | **Long View Body Updates** 및 **Time Profiler** |
| 업데이트가 반복되는 원인 | **Show Causes → Cause & Effect Graph** |
| 스크롤 끊김 | **Hitches** 타임라인 |

새 도구의 Long View Body Updates는 **500µs 초과 주황색, 1ms 초과 빨간색**이다. 이 레인의 느린 항목 수를 전체 실행 횟수로 해석하지 않는다. 지원되는 기기 OS가 필요하다.

출처: [Xcode 26 Release Notes](https://developer.apple.com/documentation/xcode-release-notes/xcode-26-release-notes) · [SwiftUI 성능 분석 안내](https://developer.apple.com/documentation/xcode/understanding-and-improving-swiftui-performance).

## 1. View Body 실행 횟수 측정하기

이전 Time Profiler 기록에 View Body instrument를 추가한다. 기존 기록에 없는 계측 데이터를 소급해서 볼 수는 없으므로 **새로 녹화해야 한다**. 코드가 바뀌지 않았다면 앱을 다시 빌드·설치할 필요는 없다.

1. Instruments의 **+Instrument** 버튼으로 라이브러리를 연다.
2. Filter에 `SwiftUI`를 입력하고 **View Body**를 Track Area로 끌어 넣는다. 원문에서는 추가 후 **Next Recording** 설정 화면으로 이동한다.
3. Record를 누르고 iPhone에서 **Collections** 탭을 눌러 Hang을 재현한다. 멈춤이 끝나면 기록을 종료한다.
4. Hang 구간을 **Control(⌃)-click**하고 **Set Inspection Range and Zoom**을 선택한다. 구버전에서 **Set Inspection Range**만 보이면 Option(⌥)을 눌러 전환한다.
5. **View Body** 트랙을 선택하고 아래 요약에서 앱 이름인 **ImageViewer** 행을 펼쳐 `ThumbnailView`를 확인한다.

설치된 Instruments 버전에 따라 도구 이름과 화면 배치는 달라질 수 있다. 원문은 View Body 트랙의 각 구간을 개별 `body` 실행으로 표시하고, 뷰를 선언한 앱·프레임워크별로 묶는다. **1ms보다 긴 실행은 주황색**, 짧은 실행은 초록색이다. 주황색 하나만으로 문제를 확정하기보다 긴 실행이 연속해서 쌓이는지 살핀다.

<img src="Assets/7-ReducingMainThreadWorkByDoingLess/1-body-duration@2x.png" alt="View Body 트랙에서 ThumbnailView의 개별 body 실행 시간 확인" width="600" />

### 원문의 측정 결과

| 항목 | 초기 HStack 구성에서 확인한 값 |
| --- | --- |
| `ThumbnailView.body` 실행 횟수 | 129회 |
| 개별 실행의 평균 시간 | 약 35ms |
| 누적 시간 | 약 4.5초 |
| 처음 화면에 필요한 썸네일 수 | 화면 크기에 따라 약 30~40개 |

이 결과는 두 개선 방향을 동시에 보여 준다. 한 번의 35ms 계산도 백그라운드 실행을 검토할 만큼 길고, 129회는 초기 화면에 필요한 수보다 많다. 이번 단계에서는 먼저 **호출 횟수를 줄일 수 있는 이유**를 조사한다.

이 횟수는 Time Profiler의 Samples 열에서 얻은 값이 아니라 View Body가 계측한 실행 횟수다. 누적 CPU 시간이 비슷하더라도 두 도구가 알려 주는 정보는 다르다.

출처: [Measure the view body execution count](https://developer.apple.com/tutorials/instruments/reducing-main-thread-work-by-doing-less#Measure-the-view-body-execution-count).

## 2. 화면 밖 썸네일까지 계산하는 이유

Main Thread 트랙에서 Hang 범위를 유지한 채 Heaviest Stack Trace의 `ThumbnailView.body.getter` 호출자를 살펴본다. 원문에서는 SwiftUI의 `ViewBodyAccessor`, `DynamicBody`, `UpdateStack` 같은 내부 프레임이 보인다. 프레임워크가 앱의 뷰 코드를 호출하는 구조에서는 호출 스택만으로 뷰 구성 의도를 이해하기 어려울 수 있다.

이럴 때는 소스에서 사용 지점을 찾는다. Xcode의 Find navigator에서 `ThumbnailView`를 검색하면, 선언 외에 `ImageCollectionsView`에서 생성하는 지점을 찾을 수 있다. 그 바깥 컨테이너를 따라가면 가로 `ScrollView` 안의 `HStack`에 도달한다.

**가로 스크롤 영역이라고 해서 그 안의 뷰가 자동으로 지연 생성되는 것은 아니다.** 이 샘플의 `HStack`은 한 행의 썸네일을 모두 준비하므로, 일부만 화면에 보여도 화면 밖 항목의 계산 비용을 먼저 부담한다.

원문은 `HStack`을 Option(⌥)-click해 Quick Help를 읽고 `LazyHStack` 대안을 찾도록 안내한다. 판단 기준은 단순히 항목 수가 많고 적음이 아니라, **모든 하위 뷰를 한 번에 준비해도 충분히 빠른가**다. 이미지 처리처럼 항목당 비용이 크면 적은 수에서도 문제가 될 수 있다.

출처: [Analyze how thumbnail views are created](https://developer.apple.com/tutorials/instruments/reducing-main-thread-work-by-doing-less#Analyze-how-thumbnail-views-are-created).

## 3. LazyHStack 적용 후 다시 측정하기

변경 지점은 [ImageCollectionsView.swift](Instruments-Sandbox/Instruments-Sandbox/4-IdentifyingAHang/Views/ImageCollectionsView.swift)의 가로 스택이다. 다음은 해당 변경을 설명하기 위해 로컬 구조를 간추린 코드다.

```swift
ScrollView(.horizontal) {
    LazyHStack { // 기존 HStack을 교체
        ForEach(images) { imageFile in
            ThumbnailView(imageFile: imageFile)
        }
    }
}
```

`LazyHStack`은 화면을 채우는 데 필요한 뷰를 우선 계산한다. 썸네일 생성 함수의 내부 구현을 바꾸지 않아도 초기 화면에서 수행하는 작업 수가 줄어든다.

수정한 앱은 Xcode에서 **Product > Profile**로 다시 빌드·설치한다. 같은 Instruments 문서를 사용해 녹화하고, Collections 전환에서 발생한 Hang 범위를 선택한 뒤 View Body 요약의 실행 횟수를 비교한다. 문서를 새로 열었다면 Time Profiler 템플릿에 View Body를 다시 추가한다.

<img src="Assets/7-ReducingMainThreadWorkByDoingLess/2-lazy-body-executions@2x.png" alt="LazyHStack 적용 후 감소한 ThumbnailView body 실행 횟수를 보여 주는 원문 요약" width="600" />

원문에서는 실행 횟수가 **약 35~40회**로 줄고, Hang 시간도 약 **65% 감소**한다. Hang은 여전히 남지만 2초를 넘는 Severe 상태에서 벗어나 표시가 빨강에서 주황으로 바뀐다. 이 값은 샘플과 기기에 따른 결과이며 로컬 앱의 성능을 보장하지 않는다.

### iPhone 15에서 예상 33개 대신 38회인 이유

원문 예제에서는 화면에서 직접 보이는 썸네일을 33개로 예상했지만 실제로는 38회가 기록된다. 탭 바 아래의 행도 탭 바의 vibrancy 효과를 계산하는 데 사용되어 5개의 썸네일이 추가로 렌더링되기 때문이다.

따라서 기대값과 차이가 난다고 곧바로 중복 계산으로 결론 내리지 않는다. 반투명 UI 뒤처럼 **직접 보이지 않아도 화면 구성에 필요한 콘텐츠**가 있는지 확인한다. 이 38회 역시 SwiftUI가 항상 보장하는 고정 횟수는 아니다.

출처: [Use lazy views to render contents as needed](https://developer.apple.com/tutorials/instruments/reducing-main-thread-work-by-doing-less#Use-lazy-views-to-render-contents-as-needed).

## 4. 지연 계산의 트레이드오프: 초기 Hang이 스크롤 Hitch로 이동한다

초기 전환이 끝난 뒤 이미지 행을 가로로 스크롤하면, 이전에 보이지 않던 썸네일이 등장할 때 잠깐씩 끊긴다. 원문에서는 이미 지나온 영역으로 돌아갈 때는 부드럽게 움직인다. 새 항목의 계산을 필요할 때 수행하도록 미뤘기 때문에 발생하는 차이다.

| 관찰 지점 | HStack | LazyHStack |
| --- | --- | --- |
| Collections 첫 진입 | 모든 썸네일 준비로 긴 Hang | 초기 계산이 줄어 Hang 단축 |
| 처음 보는 항목으로 스크롤 | 이미 준비된 썸네일 표시 | 새 썸네일 계산이 발생하며 Hitch 가능 |
| 끝까지 보지 않은 항목 | 초기 계산 비용을 이미 지불 | 표시할 필요가 없다면 계산을 생략할 수 있음 |

**필요 없어져서 생략한 계산과, 나중으로 미룬 계산을 구분해야 한다.** 사용자가 끝까지 스크롤하면 미뤘던 작업도 수행한다. 그 시점은 오히려 지연에 더 민감할 수 있다.

원문은 다음 썸네일을 표시하는 약 50ms의 지연을 예로 든다. 이런 짧은 지연도 연속 동작인 스크롤에서는 눈에 띈다. 단발 입력에서의 반응성과 움직임의 부드러움은 같은 기준으로 평가할 수 없다는 의미다. 모든 상황에서 50ms가 허용된다는 기준으로 해석하지 않는다.

### Hangs에 표시가 없어도 끊길 수 있다

스크롤하면서 View Body 트랙을 보면 새 `ThumbnailView.body` 실행이 언제 발생하고 얼마나 걸리는지 확인할 수 있다. 하지만 원문 설정의 Hangs instrument는 메인 스레드가 **250ms를 넘게 응답하지 않는 구간**을 보고하므로, 더 짧은 스크롤 끊김은 Hang으로 표시하지 않는다.

<img src="Assets/7-ReducingMainThreadWorkByDoingLess/3-hangs-recording-options@2x.png" alt="Next Recording의 Hangs 설정에서 응답 지연 보고 임계값 선택" width="600" />

**Next Recording → Hangs → Reporting Threshold**에서 임계값을 바꿀 수 있다. 원문은 조사 목적 없이 너무 낮추면 불필요한 사례까지 보고될 수 있으므로 이번에는 그대로 두도록 안내한다. 실제 녹화에서는 사용 중인 버전과 선택된 임계값을 확인한다.

판단해야 할 것은 Hangs 표시의 유무만이 아니다. 실제 스크롤 동작과 같은 시점의 View Body 실행을 함께 확인해야 한다. `HStack`으로 되돌리면 이 샘플의 스크롤 Hitch는 사라지지만 초기의 긴 Hang이 돌아오므로 최종 해결이 되지는 않는다.

출처: [Discover the trade-offs of lazy computation](https://developer.apple.com/tutorials/instruments/reducing-main-thread-work-by-doing-less#Discover-the-trade-offs-of-lazy-computation).

## 실습에서 확인할 질문과 다음 단계

1. 같은 Collections 진입 구간에서 초기 실행 횟수와 Hang 시간이 모두 줄었는가?
2. 기대한 화면 항목 수와 다른 경우, 화면 구성에 필요한 추가 항목으로 설명되는가?
3. 처음 보는 이미지로 스크롤할 때 개별 `body` 실행과 끊김이 겹치는가?
4. 초기 비용 감소가 전체 계산의 생략인지, 이후 상호작용으로의 이동인지 구분했는가?

로컬에서는 이미 `LazyHStack`이 적용되어 있으므로 현재 상태를 HStack 기준 측정으로 기록하지 않도록 주의한다. 이 문서의 전후 비교 수치는 모두 Apple 원문에서 가져온 것이다.

다음 [Executing work asynchronously](https://developer.apple.com/tutorials/instruments/executing-work-asynchronously)에서는 남은 개별 썸네일 계산을 조사하고 비동기 실행을 적용한다. 지연 생성만으로 해결하지 못한 Hang과 Hitch의 원인을 계속 분석하는 단계다.

이미지 출처: [Apple — Reducing main thread work by doing less](https://developer.apple.com/tutorials/instruments/reducing-main-thread-work-by-doing-less). 원문 라이트 모드 2배율 이미지 3개를 로컬에 저장하고 표시 너비를 600px로 제한했다. 이미지 저작권은 Apple에 있다.

[이전: 실행 빈도 이해하기](6-DeterminingExecutionFrequency.md) · [Instruments 로드맵으로 돌아가기](README.md)
