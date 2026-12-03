# t_trend

iPhone 기준으로 설계한 SwiftUI 기반 주가 기술 분석 앱의 전체 Xcode 프로젝트입니다. 별도 백엔드 서버 없이 시세를 수집하고, OHLCV 캐시·기술지표·예측 계산·차트 렌더링을 iPhone 내부에서 처리합니다.

## 1. 프로젝트 구성

```text
t_trend/
├── t_trend.xcodeproj/
│   └── xcshareddata/xcschemes/t_trend.xcscheme
├── t_trend/
│   ├── TTrendApp.swift
│   ├── ContentView.swift
│   ├── MarketData.swift
│   ├── MarketService.swift
│   ├── AnalysisService.swift
│   └── ChartsView.swift
├── t_trendTests/
│   ├── AnalysisTests.swift
│   └── MarketServiceTests.swift
├── t_trendUITests/
│   └── AppUITests.swift
└── README.md
```

외부 Swift Package 의존성은 없습니다. SwiftUI와 Swift Charts를 사용합니다.

## 2. 개발 환경 및 빌드

- macOS 및 Xcode 필요
- iOS Deployment Target: 17.0
- Swift Language Version: 5.0
- 기준 기기: iPhone 13 mini

1. ZIP 압축을 풉니다.
2. `t_trend.xcodeproj`를 Xcode로 엽니다.
3. Xcode의 Signing & Capabilities에서 본인의 Team을 선택합니다.
4. 시뮬레이터 또는 연결한 iPhone 13 mini를 실행 대상으로 선택합니다.
5. `Product > Build` 또는 `⌘B`로 빌드합니다.
6. `Product > Test` 또는 `⌘U`로 단위 테스트와 UI 테스트를 실행합니다.

실제 기기에 설치하려면 Apple 개발자 서명 설정이 필요합니다. 프로젝트 번들 식별자는 `com.example.tTrend`이며, 필요하면 Xcode의 Target > Signing & Capabilities에서 변경하십시오.

## 3. 화면 구현

- 상단 `t_trend` 앱 제목은 표시하지 않습니다.
- 선택 종목의 유형·이름·코드를 표시합니다.
- 종목 메뉴와 새로고침 버튼을 상단에 둡니다.
- 기간 선택 기능은 없습니다. 최근 6개월을 고정 표시합니다.
- `ScrollView`를 사용하지 않고 세 차트를 세로로 배치합니다.
- 첫 번째 차트: 실제 가격 + 예측 범위 + 추세 + MACD/Signal
- 두 번째 차트: 실제 가격 + 예측 범위 + Slow %K/%D
- 세 번째 차트: 실제 가격 + 예측 범위 + DI+/DI-
- Prophet 예측 범위는 `#B9D8F2` 계열 반투명 파란색으로 표시합니다.
- MACD와 Signal 사이의 상승 구간은 `#87CEEB`, 하락 구간은 `#F4C58A`로 채웁니다.
- 매수는 네이비 `▲`, 매도는 빨간색 `▼`로 첫 번째 차트에만 표시합니다.
- 가격과 보조지표를 같은 plot에 겹쳐 표시하고, 오른쪽 축 라벨은 변환을 역산해 표시합니다.
- 날짜 축 라벨은 세 번째 차트에만 표시합니다.

세 차트 패널의 기준 높이는 첫 번째 112pt, 나머지 각 100pt이며, 실제 가용 높이가 더 작으면 자동으로 줄어듭니다. iPhone 13 mini 세로 화면을 우선 기준으로 했습니다. Xcode에서 해당 시뮬레이터 및 실기기 화면 확인은 반드시 수행해야 합니다.

<img width="629" height="1280" alt="image" src="https://github.com/user-attachments/assets/1c71934f-bb02-426c-bb23-39c8f935ef2d" />

## 4. 데이터 수집 및 캐시

`MarketService.swift`에 Yahoo Finance Chart endpoint 어댑터를 구현했습니다.

| 앱 종목 코드 | Yahoo Finance 요청 티커 |
|---|---|
| 102110 | 102110.KS |
| 498400 | 498400.KS |
| 466940 | 466940.KS |
| IXIC | ^IXIC |
| BTC/USD | BTC-USD |

요청은 일별 OHLCV 데이터를 사용하고, 36개월을 유지하도록 합니다. 캐시가 이미 존재하면 최근 30일 검증 구간과 마지막 저장일 다음 날 중 더 이른 날짜부터 요청해 누락 기간을 보충하고 최근 OHLCV를 다시 검증합니다. 해당 요청 구간의 기존 행은 새 응답으로 교체합니다. 캐시의 시작일이 36개월 기준보다 늦으면 전체 기간을 다시 채웁니다. 날짜별 중복은 UTC 일자 기준으로 정리합니다.

캐시 위치:

`Application Support/t_trend/<종목코드>.json`

예: `Application Support/t_trend/102110.json`

네트워크 갱신에 실패하더라도 기존 캐시를 삭제하지 않습니다. 종목별 Yahoo 티커가 실제로 OHLCV를 제공하지 않으면 해당 종목에는 데이터 오류가 표시됩니다. 다른 종목으로 임의 대체하거나 가짜 데이터를 만들지 않습니다. 영업일 캘린더는 주말을 제외하지만 KRX·미국 시장의 개별 공휴일 캘린더를 내장하지 않았으므로 휴장일은 공급자가 반환하는 실제 행을 기준으로 처리합니다.

### 데이터 제공자 주의사항

Yahoo Finance의 Chart endpoint는 앱에서 호출할 수 있는 공식·보장형 상용 API로 취급하지 않았습니다. URL/응답 구조, 접속 제한, 호출 빈도, 이용 조건이 바뀔 수 있습니다. 특히 모든 KRX ETF 코드에 대한 데이터 가용성을 보장하지 않습니다. 배포 또는 상업적 사용 전에는 종목별 응답을 실기기에서 검증하고, 데이터 재배포 권리를 포함한 계약형 공급자로 교체하는 것을 권장합니다. 수집 구현은 `MarketDataProvider` 프로토콜로 분리했고, 현재 기본 구현체는 `YahooFinanceChartProvider`입니다. 공급자 교체 시 새 프로토콜 구현체를 만들고 `MarketService` 초기화에 주입하면 됩니다.

## 5. 기술지표 계산

### MACD

- EMA 12: 단기 지수이동평균
- EMA 26: 장기 지수이동평균
- MACD = EMA(12) - EMA(26)
- Signal = MACD의 EMA(9)
- Histogram = MACD - Signal

EMA는 Python 원본의 `ewm(span=..., adjust=False)` 재귀식을 사용합니다.

### Stochastic

- 최근 14개 거래 구간의 최고가·최저가
- Fast %K = 100 × (종가 - 14일 최저가) / (14일 최고가 - 14일 최저가)
- Slow %K = Fast %K의 3기간 평균
- Slow %D = Slow %K의 3기간 평균
- 14일 전체 데이터가 모이기 전 및 분모가 0인 구간은 결측값 처리

### DMI / ADX

- 기간 14
- Wilder 방식의 TR, +DM, -DM 평활
- DI+와 DI-를 세 번째 차트에 표시
- ADX는 매수·매도 조건 계산 및 테스트를 위해 산출하되 차트 선으로는 표시하지 않음

### 신호

매수:

- MACD > MACD Signal
- Slow %K > Slow %D
- DI+ > DI-

매도:

- MACD < MACD Signal
- Slow %K < Slow %D
- DI+ < DI-

세 조건이 동시에 참인 거래일마다 표시합니다. 교차 이벤트로 바꾸지 않았습니다.

## 6. Prophet 구현 범위에 관한 중요 고지

이 프로젝트에는 iOS에서 실행되는 `OnDeviceProphetStyleForecaster`를 포함합니다. 이 구현은 다음 구성으로 만든 로컬 가산 예측 모델입니다.

- 선형 추세와 최대 20개 구간 변화점(changepoints)
- 36개월에 가까운 데이터가 있을 때 연간 Fourier 계절성 항
- Python 설정을 반영해 주간 계절성은 사용하지 않음
- 잔차 표준편차와 Python Prophet 기본 80% interval width를 참고한 예측 구간
- 과거 적합값 및 미래 10개 거래 구간 출력

중요: 이것은 Meta의 공식 Python Prophet 1.1.5를 Swift/Stan으로 포팅한 코드가 아니며, Python Prophet과 수치적으로 동일하지 않습니다. Stan 기반 추정, Prophet의 changepoint 사전분포 및 불확실성 생성 절차를 그대로 재현하지 않습니다. 화면에 Prophet 스타일의 `trend`, 하한, 상한을 제공하는 온디바이스 근사 구현입니다. 따라서 Python Prophet 1.1.5와 동일한 예측 결과가 필요하다면 별도의 정식 포팅 및 표본 데이터 대조 검증이 필요합니다. 이 차이를 숨기거나 현재 모델을 정식 Prophet이라고 간주해서는 안 됩니다.

## 7. 테스트 범위

`t_trendTests`:

- 5개 종목 메타데이터
- UTC 날짜 기준 캐시 데이터 중복 제거 및 정렬
- 장기 미갱신 데이터의 누락 구간 보충 및 최근 30일 재검증 시작일
- Stochastic 워밍업 구간 및 평활
- DI+/DI- 및 ADX 워밍업 구간
- 분석 데이터 및 미래 예측 구간 생성

`t_trendUITests`:

- 메인 화면 표시
- `t_trend` 상단 제목이 없는지 확인
- 종목 선택 메뉴 및 새로고침 버튼 존재 확인
- 세로 스크롤 컨테이너가 없는지 확인

## 8. 이 프로젝트에서 실행하지 못한 검증

현재 프로젝트 생성 환경에는 macOS Xcode 및 iOS Simulator가 설치되어 있지 않아 `xcodebuild`, iPhone 13 mini 시뮬레이터 빌드, 실제 네트워크 연결을 이용한 종목별 OHLCV 수신 테스트를 실행하지 못했습니다. 대신 `MarketData`, `AnalysisService`, `MarketService`를 Linux Swift 테스트 하네스에서 분리 실행해 단위 테스트 8개가 통과하는 것을 확인했고, 모든 Swift 파일의 문법 파싱, Xcode 프로젝트 plist 및 공유 scheme XML도 검사했습니다. SwiftUI/Swift Charts 화면과 UI 테스트는 iOS SDK가 필요하므로 macOS Xcode에서 최종 빌드·실행해야 합니다.
