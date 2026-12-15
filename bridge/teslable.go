// Package teslable는 앱(Swift)의 블루투스 연결 위에서 테슬라 공식 vehicle-command
// 프로토콜(세션·암호화·명령)을 실행하는 다리입니다. gomobile bind로 iOS 프레임워크가 됩니다.
//
// 역할 나눔:
//   - Swift: CoreBluetooth로 차를 찾고 연결, 받은 조각을 Feed()로 넘김, Write()로 받은 묶음을 MTU 조각으로 나눠 씀
//   - Go: 길이 머리(2바이트) 붙이기·조각 모으기, 세션, 암호화, 명령·상태 읽기
package teslable

import (
	"context"
	"crypto/ecdh"
	"crypto/sha1"
	"encoding/json"
	"errors"
	"fmt"
	"strings"
	"sync"
	"time"

	"github.com/teslamotors/vehicle-command/pkg/connector"
	"github.com/teslamotors/vehicle-command/pkg/protocol"
	"github.com/teslamotors/vehicle-command/pkg/protocol/protobuf/carserver"
	universal "github.com/teslamotors/vehicle-command/pkg/protocol/protobuf/universalmessage"
	"github.com/teslamotors/vehicle-command/pkg/protocol/protobuf/vcsec"
	"github.com/teslamotors/vehicle-command/pkg/vehicle"
	"google.golang.org/protobuf/proto"
)

// Transport는 Swift가 구현합니다.
type Transport interface {
	// Write는 길이 머리가 붙은 한 묶음을 차에 씁니다(Swift가 MTU 크기로 나눠 순서대로 씀).
	Write(frame []byte) error
	// Close는 블루투스 연결을 끊습니다.
	Close()
}

const maxMessage = 1024

// LocalName은 VIN으로 차가 광고하는 블루투스 이름을 만듭니다 (S + SHA1(VIN) 앞 8바이트 + C).
func LocalName(vin string) string {
	d := sha1.Sum([]byte(vin))
	return fmt.Sprintf("S%02xC", d[:8])
}

// PublicKey는 32바이트 개인키 스칼라에서 65바이트 공개키(비압축)를 만듭니다.
func PublicKey(privateScalar []byte) []byte {
	k, err := ecdh.P256().NewPrivateKey(privateScalar)
	if err != nil {
		return nil
	}
	return k.PublicKey().Bytes()
}

type conn struct {
	vin    string
	t      Transport
	inbox  chan []byte
	mu     sync.Mutex
	buf    []byte
	lastRx time.Time
	closed bool
}

func (c *conn) Receive() <-chan []byte                    { return c.inbox }
func (c *conn) VIN() string                               { return c.vin }
func (c *conn) PreferredAuthMethod() connector.AuthMethod { return connector.AuthMethodGCM }
func (c *conn) RetryInterval() time.Duration              { return time.Second }
func (c *conn) AllowedLatency() time.Duration             { return 4 * time.Second }

func (c *conn) Close() {
	c.mu.Lock()
	defer c.mu.Unlock()
	if c.closed {
		return
	}
	c.closed = true
	c.t.Close()
}

func (c *conn) Send(_ context.Context, b []byte) error {
	out := make([]byte, 0, len(b)+2)
	out = append(out, byte(len(b)>>8), byte(len(b)))
	out = append(out, b...)
	return c.t.Write(out)
}

func (c *conn) feed(p []byte) {
	c.mu.Lock()
	defer c.mu.Unlock()
	if time.Since(c.lastRx) > time.Second {
		c.buf = nil
	}
	c.lastRx = time.Now()
	c.buf = append(c.buf, p...)
	for len(c.buf) >= 2 {
		n := int(c.buf[0])<<8 | int(c.buf[1])
		if n > maxMessage {
			c.buf = nil
			return
		}
		if len(c.buf) < 2+n {
			return
		}
		msg := make([]byte, n)
		copy(msg, c.buf[2:2+n])
		c.buf = c.buf[2+n:]
		select {
		case c.inbox <- msg:
		default:
		}
	}
}

// Client는 한 번의 블루투스 연결 동안 쓰는 차 연결입니다.
type Client struct {
	c       *conn
	v       *vehicle.Vehicle
	pub     *ecdh.PublicKey
	infoOK  bool
	vcsecOK bool
	mu      sync.Mutex
}

// NewClient는 연결을 만들고 디스패처를 시작합니다. privateScalar는 32바이트.
func NewClient(vin string, privateScalar []byte, t Transport) (*Client, error) {
	if len(privateScalar) != 32 {
		return nil, errors.New("개인키 길이가 올바르지 않음")
	}
	nk, err := ecdh.P256().NewPrivateKey(privateScalar)
	if err != nil {
		return nil, err
	}
	c := &conn{vin: vin, t: t, inbox: make(chan []byte, connector.BufferSize)}
	key := protocol.UnmarshalECDHPrivateKey(privateScalar)
	v, err := vehicle.NewVehicle(c, key, nil)
	if err != nil {
		return nil, err
	}
	ctx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
	defer cancel()
	if err := v.Connect(ctx); err != nil {
		return nil, err
	}
	return &Client{c: c, v: v, pub: nk.PublicKey()}, nil
}

// Feed는 Swift가 받은 블루투스 알림 조각을 넘깁니다.
func (cl *Client) Feed(p []byte) { cl.c.feed(p) }

// Disconnect는 세션을 정리하고 연결을 닫습니다.
func (cl *Client) Disconnect() {
	cl.v.Disconnect()
	cl.c.Close()
}

func ctxSec(s int) (context.Context, context.CancelFunc) {
	return context.WithTimeout(context.Background(), time.Duration(s)*time.Second)
}

// StartSecurity는 보안 장치(VCSEC) 세션을 엽니다. 차가 자고 있어도 됩니다.
func (cl *Client) StartSecurity() error {
	ctx, cancel := ctxSec(12)
	defer cancel()
	if err := cl.v.StartSession(ctx, []universal.Domain{universal.Domain_DOMAIN_VEHICLE_SECURITY}); err != nil {
		return err
	}
	cl.mu.Lock()
	cl.vcsecOK = true
	cl.mu.Unlock()
	return nil
}

// StartInfotainment는 인포테인먼트 세션을 엽니다(차가 깨어 있어야 함 — 깨우지는 않음).
func (cl *Client) StartInfotainment() error {
	ctx, cancel := ctxSec(8)
	defer cancel()
	if err := cl.v.StartSession(ctx, []universal.Domain{universal.Domain_DOMAIN_INFOTAINMENT}); err != nil {
		return err
	}
	cl.mu.Lock()
	cl.infoOK = true
	cl.mu.Unlock()
	return nil
}

// SendAddKeyRequest는 키 등록 요청을 보냅니다. 이후 차 안에서 키 카드를 대면 등록됩니다.
func (cl *Client) SendAddKeyRequest() error {
	ctx, cancel := ctxSec(10)
	defer cancel()
	return cl.v.SendAddKeyRequest(ctx, cl.pub, true, vcsec.KeyFormFactor_KEY_FORM_FACTOR_IOS_DEVICE)
}

// 문 번호: 0 운전석(앞 왼쪽), 1 조수석(앞 오른쪽), 2 뒤 왼쪽, 3 뒤 오른쪽
func (cl *Client) closure(req *vcsec.ClosureMoveRequest) error {
	payload, err := proto.Marshal(&vcsec.UnsignedMessage{
		SubMessage: &vcsec.UnsignedMessage_ClosureMoveRequest{ClosureMoveRequest: req},
	})
	if err != nil {
		return err
	}
	ctx, cancel := ctxSec(4)
	defer cancel()
	rsp, err := cl.v.Send(ctx, universal.Domain_DOMAIN_VEHICLE_SECURITY, payload, connector.AuthMethodGCM)
	if err != nil {
		return err
	}
	var from vcsec.FromVCSECMessage
	if len(rsp) > 0 && proto.Unmarshal(rsp, &from) == nil {
		if e := from.GetNominalError(); e != nil {
			return fmt.Errorf("차가 거절함: %v", e.GetGenericError())
		}
	}
	return nil
}

// OpenDoor는 문 하나를 엽니다(모델 Y는 걸쇠를 풀어 살짝 엶).
// locked: 앱이 아는 잠금 상태 1 잠김, 0 풀림, -1 모름. 잠김이면 먼저 풀고, 모르면 짧게(3초) 물어봄.
// (예전엔 매번 10초짜리 상태 묻기 + 10초짜리 열기라, 답 하나가 빠지면 20초 동안 아무것도 안 됐음 — v1.0.2 기록)
func (cl *Client) OpenDoor(which int, locked int) error {
	if locked < 0 {
		ctx, cancel := ctxSec(3)
		if st, err := cl.v.BodyControllerState(ctx); err == nil {
			if st.GetVehicleLockState() != vcsec.VehicleLockState_E_VEHICLELOCKSTATE_UNLOCKED {
				locked = 1
			} else {
				locked = 0
			}
		}
		cancel()
	}
	if locked == 1 {
		ctx, cancel := ctxSec(4)
		err := cl.v.Unlock(ctx)
		cancel()
		if err != nil {
			return err
		}
	}
	open := vcsec.ClosureMoveType_E_CLOSURE_MOVE_TYPE_OPEN
	req := &vcsec.ClosureMoveRequest{}
	switch which {
	case 0:
		req.FrontDriverDoor = open
	case 1:
		req.FrontPassengerDoor = open
	case 2:
		req.RearDriverDoor = open
	case 3:
		req.RearPassengerDoor = open
	default:
		return errors.New("문 번호가 올바르지 않음")
	}
	return cl.closure(req)
}

// OpenFrunk는 프렁크를 엽니다(닫기는 손으로).
func (cl *Client) OpenFrunk() error {
	ctx, cancel := ctxSec(4)
	defer cancel()
	return cl.v.OpenFrunk(ctx)
}

// ToggleTrunk는 전동 트렁크를 열거나 닫습니다(움직이는 중이면 멈춤).
func (cl *Client) ToggleTrunk() error {
	ctx, cancel := ctxSec(10)
	defer cancel()
	return cl.v.ActuateTrunk(ctx)
}

type bodyJSON struct {
	Doors  [4]int `json:"doors"` // 0 닫힘 1 열림 2 덜 닫힘 3 모름 5 여는 중 6 닫는 중
	Trunk  int    `json:"trunk"`
	Port   int    `json:"port"` // 충전 포트 0 닫힘 1 열림
	Frunk  int    `json:"frunk"`
	Locked bool   `json:"locked"`
	Asleep bool   `json:"asleep"`
}

// BodyStatus는 문·트렁크·잠금 상태를 JSON으로 돌려줍니다(보안 장치, 차가 자도 됨).
func (cl *Client) BodyStatus() string {
	ctx, cancel := ctxSec(2)
	defer cancel()
	st, err := cl.v.BodyControllerState(ctx)
	if err != nil {
		return errJSON(err)
	}
	c := st.GetClosureStatuses()
	b := bodyJSON{
		Doors: [4]int{int(c.GetFrontDriverDoor()), int(c.GetFrontPassengerDoor()),
			int(c.GetRearDriverDoor()), int(c.GetRearPassengerDoor())},
		Trunk: int(c.GetRearTrunk()),
		Frunk: int(c.GetFrontTrunk()),
		Port:  int(c.GetChargePort()),
		Locked: st.GetVehicleLockState() == vcsec.VehicleLockState_E_VEHICLELOCKSTATE_LOCKED ||
			st.GetVehicleLockState() == vcsec.VehicleLockState_E_VEHICLELOCKSTATE_SELECTIVE_UNLOCKED,
		Asleep: st.GetVehicleSleepStatus() == vcsec.VehicleSleepStatus_E_VEHICLE_SLEEP_STATUS_ASLEEP,
	}
	out, _ := json.Marshal(b)
	return string(out)
}

type tireJSON struct {
	Bar  [4]float64 `json:"bar"` // FL FR RL RR, 0이면 값 없음
	Warn [4]bool    `json:"warn"`
}

// TirePressure는 공기압(bar)을 JSON으로 돌려줍니다(인포테인먼트 필요).
func (cl *Client) TirePressure() string {
	ctx, cancel := ctxSec(4)
	defer cancel()
	d, err := cl.v.GetState(ctx, vehicle.StateCategoryTirePressure)
	if err != nil {
		return errJSON(err)
	}
	t := d.GetTirePressureState()
	j := tireJSON{
		Bar: [4]float64{float64(t.GetTpmsPressureFl()), float64(t.GetTpmsPressureFr()),
			float64(t.GetTpmsPressureRl()), float64(t.GetTpmsPressureRr())},
		Warn: [4]bool{t.GetTpmsHardWarningFl() || t.GetTpmsSoftWarningFl(), t.GetTpmsHardWarningFr() || t.GetTpmsSoftWarningFr(),
			t.GetTpmsHardWarningRl() || t.GetTpmsSoftWarningRl(), t.GetTpmsHardWarningRr() || t.GetTpmsSoftWarningRr()},
	}
	out, _ := json.Marshal(j)
	return string(out)
}

type chargeJSON struct {
	Level  *int     `json:"level"`  // 배터리 % (없으면 null)
	Usable *int     `json:"usable"` // 쓸 수 있는 배터리 %
	Km     *float64 `json:"km"`     // 주행 가능 거리 km (차 값은 마일)
	EstKm  *float64 `json:"estKm"`  // 최근 운전 습관 기준 예상 거리 km
	Limit  *int     `json:"limit"`  // 충전 한도 %
	State  string   `json:"state"`  // 충전 상태: 끊김·전원 없음·시작·충전 중·완료·멈춤·보정·모름 (값 없으면 "")
}

// Charge는 배터리 %·주행 가능 거리·충전 상태를 JSON으로 돌려줍니다(인포테인먼트 필요).
// TITA 신호 해석 때 대조용으로 주행 기록에 남깁니다.
func (cl *Client) Charge() string {
	ctx, cancel := ctxSec(4)
	defer cancel()
	d, err := cl.v.GetState(ctx, vehicle.StateCategoryCharge)
	if err != nil {
		return errJSON(err)
	}
	cs := d.GetChargeState()
	if cs == nil {
		return errJSON(errors.New("충전 상태 없음"))
	}
	const km = 1.609344
	var j chargeJSON
	if x, ok := cs.GetOptionalBatteryLevel().(*carserver.ChargeState_BatteryLevel); ok {
		v := int(x.BatteryLevel)
		j.Level = &v
	}
	if x, ok := cs.GetOptionalUsableBatteryLevel().(*carserver.ChargeState_UsableBatteryLevel); ok {
		v := int(x.UsableBatteryLevel)
		j.Usable = &v
	}
	if x, ok := cs.GetOptionalBatteryRange().(*carserver.ChargeState_BatteryRange); ok {
		v := float64(x.BatteryRange) * km
		j.Km = &v
	}
	if x, ok := cs.GetOptionalEstBatteryRange().(*carserver.ChargeState_EstBatteryRange); ok {
		v := float64(x.EstBatteryRange) * km
		j.EstKm = &v
	}
	if x, ok := cs.GetOptionalChargeLimitSoc().(*carserver.ChargeState_ChargeLimitSoc); ok {
		v := int(x.ChargeLimitSoc)
		j.Limit = &v
	}
	if s := cs.GetChargingState(); s != nil && s.GetType() != nil {
		switch {
		case s.GetDisconnected() != nil:
			j.State = "끊김"
		case s.GetNoPower() != nil:
			j.State = "전원 없음"
		case s.GetStarting() != nil:
			j.State = "시작"
		case s.GetCharging() != nil:
			j.State = "충전 중"
		case s.GetComplete() != nil:
			j.State = "완료"
		case s.GetStopped() != nil:
			j.State = "멈춤"
		case s.GetCalibrating() != nil:
			j.State = "보정"
		default:
			j.State = "모름"
		}
	}
	if j.Level == nil && j.Km == nil && j.State == "" {
		return errJSON(errors.New("충전 값 없음"))
	}
	out, _ := json.Marshal(j)
	return string(out)
}

type mediaJSON struct {
	Title   string `json:"title"`
	Artist  string `json:"artist"`
	Album   string `json:"album"`
	Station string `json:"station"`
	Source  string `json:"source"`
	Playing bool   `json:"playing"`
	Detail  bool   `json:"detail"` // 앨범 등 자세한 정보를 받았는지 (못 받았으면 앨범을 비우지 말 것)
}

// Media는 지금 재생 중인 곡 정보를 JSON으로 돌려줍니다(인포테인먼트 필요).
func (cl *Client) Media() string {
	ctx, cancel := ctxSec(4)
	defer cancel()
	d, err := cl.v.GetState(ctx, vehicle.StateCategoryMedia)
	if err != nil {
		return errJSON(err)
	}
	j := mediaFrom(d)
	ctx2, cancel2 := ctxSec(3)
	defer cancel2()
	if dd, err := cl.v.GetState(ctx2, vehicle.StateCategoryMediaDetail); err == nil {
		mediaDetailInto(dd, j)
	}
	out, _ := json.Marshal(j)
	return string(out)
}

func mediaFrom(d *carserver.VehicleData) *mediaJSON {
	m := d.GetMediaState()
	if m == nil {
		return nil
	}
	return &mediaJSON{
		Title:   m.GetNowPlayingTitle(),
		Artist:  m.GetNowPlayingArtist(),
		Playing: strings.Contains(strings.ToLower(m.GetMediaPlaybackStatus().String()), "play"),
	}
}

func mediaDetailInto(d *carserver.VehicleData, j *mediaJSON) {
	if md := d.GetMediaDetailState(); md != nil && j != nil {
		j.Album = md.GetNowPlayingAlbum()
		j.Station = md.GetNowPlayingStation()
		j.Source = md.GetNowPlayingSourceString()
		j.Detail = true
	}
}

// Drive는 차가 알려 주는 현재 속도(km/h)와 기어를 JSON으로 돌려줍니다 {"kmh": 숫자, "shift": "P|R|N|D|"}.
// 속도 값이 없으면 -1.
func (cl *Client) Drive() string {
	ctx, cancel := ctxSec(2)
	defer cancel()
	d, err := cl.v.GetState(ctx, vehicle.StateCategoryDrive)
	if err != nil {
		return errJSON(err)
	}
	out, _ := json.Marshal(driveFrom(d))
	return string(out)
}

func driveFrom(d *carserver.VehicleData) map[string]any {
	ds := d.GetDriveState()
	if ds == nil {
		return nil
	}
	kmh := -1.0
	shift := ""
	// 차량 데이터의 속도 단위는 mph
	mph := float64(ds.GetSpeedFloat())
	if mph == 0 {
		mph = float64(ds.GetSpeed())
	}
	kmh = mph * 1.609344
	if st := ds.GetShiftState(); st != nil {
		switch {
		case st.GetP() != nil:
			shift = "P"
		case st.GetR() != nil:
			shift = "R"
		case st.GetN() != nil:
			shift = "N"
		case st.GetD() != nil:
			shift = "D"
		}
	}
	return map[string]any{"kmh": kmh, "shift": shift}
}

type cabinJSON struct {
	In      *float64 `json:"in"`      // 실내 온도 °C (없으면 null)
	Out     *float64 `json:"out"`     // 실외 온도 °C
	Keeper  *string  `json:"keeper"`  // 공조 유지 모드: off·on·dog·camp
	Climate *bool    `json:"climate"` // 공조 켜짐
	Bio     *bool    `json:"bio"`     // 생화학 방어 모드
	Windows *bool    `json:"windows"` // 창문 하나라도 열림
	Win     []bool   `json:"win"`     // 창문 4장 [운전석, 조수석, 운전석 뒤, 조수석 뒤] (v1.0.14, 기록용)
	Sentry  *bool    `json:"sentry"`  // 센트리 모드
}

// Cabin은 실내·실외 온도, 캠핑 모드, 창문 열림을 JSON으로 돌려줍니다(인포테인먼트 필요).
func (cl *Client) Cabin() string {
	ctx, cancel := ctxSec(4)
	defer cancel()
	var j cabinJSON
	got := false
	if d, err := cl.v.GetState(ctx, vehicle.StateCategoryClimate); err == nil {
		got = climateInto(d, &j) || got
	}
	ctx2, cancel2 := ctxSec(4)
	defer cancel2()
	if d, err := cl.v.GetState(ctx2, vehicle.StateCategoryClosures); err == nil {
		got = closuresInto(d, &j) || got
	}
	if !got {
		return errJSON(errors.New("실내 상태 없음"))
	}
	out, _ := json.Marshal(j)
	return string(out)
}

func climateInto(d *carserver.VehicleData, j *cabinJSON) bool {
	cs := d.GetClimateState()
	if cs == nil {
		return false
	}
	if x, ok := cs.GetOptionalInsideTempCelsius().(*carserver.ClimateState_InsideTempCelsius); ok {
		v := float64(x.InsideTempCelsius)
		j.In = &v
	}
	if x, ok := cs.GetOptionalOutsideTempCelsius().(*carserver.ClimateState_OutsideTempCelsius); ok {
		v := float64(x.OutsideTempCelsius)
		j.Out = &v
	}
	if m := cs.GetClimateKeeperMode(); m != nil && m.GetType() != nil {
		k := ""
		switch {
		case m.GetParty() != nil:
			k = "camp"
		case m.GetDog() != nil:
			k = "dog"
		case m.GetOn() != nil:
			k = "on"
		case m.GetOff() != nil:
			k = "off"
		}
		if k != "" {
			j.Keeper = &k
		}
	}
	if x, ok := cs.GetOptionalIsClimateOn().(*carserver.ClimateState_IsClimateOn); ok {
		v := x.IsClimateOn
		j.Climate = &v
	}
	if x, ok := cs.GetOptionalBioweaponModeOn().(*carserver.ClimateState_BioweaponModeOn); ok {
		v := x.BioweaponModeOn
		j.Bio = &v
	}
	return true
}

func closuresInto(d *carserver.VehicleData, j *cabinJSON) bool {
	c := d.GetClosuresState()
	if c == nil {
		return false
	}
	w := windowsOf(c)
	open := w[0] || w[1] || w[2] || w[3]
	j.Windows = &open
	j.Win = w
	if sm := c.GetSentryModeState(); sm != nil && sm.GetType() != nil {
		on := sm.GetOff() == nil
		j.Sentry = &on
	}
	return true
}

// Snapshot은 기어·속도·위치(와 slow면 음악·앨범·실내)를 차에 한 번만 물어 JSON으로 돌려줍니다.
// 예전엔 항목마다 따로 물어 1초에 4번 가까이 요청 → 차가 일부 요청에 답하지 않아(4·8초 시간 초과) 다른 값까지 멈췄음.
// {"drive":{...}|null, "loc":{...}|null, "media":{...}|null, "cabin":{...}|null}
func (cl *Client) Snapshot(slow bool) string {
	ctx, cancel := ctxSec(3)
	defer cancel()
	g := &carserver.GetVehicleData{GetDriveState: &carserver.GetDriveState{}, GetLocationState: &carserver.GetLocationState{}}
	if slow {
		g.GetMediaState = &carserver.GetMediaState{}
		g.GetMediaDetailState = &carserver.GetMediaDetailState{}
		g.GetClimateState = &carserver.GetClimateState{}
		g.GetClosuresState = &carserver.GetClosuresState{}
	}
	action := carserver.Action{ActionMsg: &carserver.Action_VehicleAction{VehicleAction: &carserver.VehicleAction{
		VehicleActionMsg: &carserver.VehicleAction_GetVehicleData{GetVehicleData: g}}}}
	payload, err := proto.Marshal(&action)
	if err != nil {
		return errJSON(err)
	}
	rb, err := cl.v.Send(ctx, universal.Domain_DOMAIN_INFOTAINMENT, payload, connector.AuthMethodGCM)
	if err != nil {
		return errJSON(err)
	}
	var rsp carserver.Response
	if err := proto.Unmarshal(rb, &rsp); err != nil {
		return errJSON(err)
	}
	if rsp.GetActionStatus().GetResult() == carserver.OperationStatus_E_OPERATIONSTATUS_ERROR {
		return errJSON(errors.New("차가 거절: " + rsp.GetActionStatus().GetResultReason().GetPlainText()))
	}
	d := rsp.GetVehicleData()
	if d == nil {
		return errJSON(errors.New("값 없음"))
	}
	out := map[string]any{"drive": driveFrom(d)}
	if l := locFrom(d); l != nil {
		out["loc"] = l
	}
	if slow {
		if m := mediaFrom(d); m != nil {
			mediaDetailInto(d, m)
			out["media"] = m
		}
		var cj cabinJSON
		a := climateInto(d, &cj)
		b := closuresInto(d, &cj)
		if a || b {
			out["cabin"] = cj
		}
	}
	o, _ := json.Marshal(out)
	return string(o)
}

// ToggleMedia는 차에서 음악 재생·일시정지를 바꿉니다.
func (cl *Client) ToggleMedia() error {
	ctx, cancel := ctxSec(6)
	defer cancel()
	return cl.v.ToggleMediaPlayback(ctx)
}

// VentWindows는 창문을 환기 위치로 살짝 내립니다.
func (cl *Client) VentWindows() error {
	ctx, cancel := ctxSec(6)
	defer cancel()
	return cl.v.VentWindows(ctx)
}

func windowsOf(c *carserver.ClosuresState) []bool {
	return []bool{c.GetWindowOpenDriverFront(), c.GetWindowOpenPassengerFront(),
		c.GetWindowOpenDriverRear(), c.GetWindowOpenPassengerRear()}
}

// ToggleWindows는 누른 순간의 창문 상태를 차에 다시 물어서, 하나라도 열려 있으면 모두 닫고
// 모두 닫혀 있으면 모두 환기 위치로 엽니다 (v1.0.14). 앱에 남은 예전 값으로 고르지 않음.
// 차에 못 물으면 hint(앱이 아는 값: 1 열림, 0 닫힘, -1 모름)로 고르고, 그것도 모르면 오류.
// 돌려주는 값: "close 1,0,0,0" 또는 "vent 0,0,0,0" (고른 동작 + 그때 창문 4장, 1 = 열림, ? = 못 읽음)
func (cl *Client) ToggleWindows(hint int) (string, error) {
	ctx, cancel := ctxSec(4)
	defer cancel()
	state := "?,?,?,?"
	open := hint == 1
	known := hint == 0 || hint == 1
	if d, err := cl.v.GetState(ctx, vehicle.StateCategoryClosures); err == nil {
		if c := d.GetClosuresState(); c != nil {
			w := windowsOf(c)
			b := func(x bool) string {
				if x {
					return "1"
				}
				return "0"
			}
			state = b(w[0]) + "," + b(w[1]) + "," + b(w[2]) + "," + b(w[3])
			open = w[0] || w[1] || w[2] || w[3]
			known = true
		}
	}
	if !known {
		return "", errors.New("창문 상태를 못 읽음")
	}
	// v1.0.15: 12/15 기록에서 내린 직후(구동 꺼짐) 닫기·환기가 6초 안에 답이 없어 실패한 적이 여러 번 →
	// 10초 기다리고, 실패하면 같은 동작을 한 번 더 (닫기·환기는 같은 걸 두 번 보내도 결과가 같음)
	act := "vent "
	run := cl.v.VentWindows
	if open {
		act, run = "close ", cl.v.CloseWindows
	}
	var err error
	for try := 0; try < 2; try++ {
		ctx2, cancel2 := ctxSec(10)
		err = run(ctx2)
		cancel2()
		if err == nil {
			break
		}
	}
	return act + state, err
}

// CloseWindows는 창문을 모두 닫습니다.
func (cl *Client) CloseWindows() error {
	ctx, cancel := ctxSec(6)
	defer cancel()
	return cl.v.CloseWindows(ctx)
}

// SetKeeper는 공조 유지 모드를 바꿉니다: 0 끄기, 1 도그, 2 캠핑.
func (cl *Client) SetKeeper(mode int) error {
	ctx, cancel := ctxSec(6)
	defer cancel()
	m := vehicle.ClimateKeeperModeOff
	switch mode {
	case 1:
		m = vehicle.ClimateKeeperModeDog
	case 2:
		m = vehicle.ClimateKeeperModeCamp
	}
	return cl.v.SetClimateKeeperMode(ctx, m, true)
}

// SetLocked는 잠그거나(true) 잠금을 풉니다(false). 차가 잠들어 있어도 됨.
func (cl *Client) SetLocked(lock bool) error {
	ctx, cancel := ctxSec(6)
	defer cancel()
	if lock {
		return cl.v.Lock(ctx)
	}
	return cl.v.Unlock(ctx)
}

// SetChargePort는 충전 포트를 열거나 닫습니다. 차가 잠들어 있어도 됨.
func (cl *Client) SetChargePort(open bool) error {
	ctx, cancel := ctxSec(6)
	defer cancel()
	if open {
		return cl.v.OpenChargePort(ctx)
	}
	return cl.v.CloseChargePort(ctx)
}

// SetClimate는 공조를 켜거나 끕니다.
func (cl *Client) SetClimate(on bool) error {
	ctx, cancel := ctxSec(6)
	defer cancel()
	if on {
		return cl.v.ClimateOn(ctx)
	}
	return cl.v.ClimateOff(ctx)
}

// SetBioweapon은 생화학 방어 모드를 켜거나 끕니다.
func (cl *Client) SetBioweapon(on bool) error {
	ctx, cancel := ctxSec(6)
	defer cancel()
	return cl.v.SetBioweaponDefenseMode(ctx, on, true)
}

// SetSentry는 센트리 모드를 켜거나 끕니다.
func (cl *Client) SetSentry(on bool) error {
	ctx, cancel := ctxSec(6)
	defer cancel()
	return cl.v.SetSentryMode(ctx, on)
}

// MediaNext·MediaPrev는 다음·이전 곡.
func (cl *Client) MediaNext() error {
	ctx, cancel := ctxSec(6)
	defer cancel()
	return cl.v.MediaNextTrack(ctx)
}

func (cl *Client) MediaPrev() error {
	ctx, cancel := ctxSec(6)
	defer cancel()
	return cl.v.MediaPreviousTrack(ctx)
}

type locJSON struct {
	Lat     float64  `json:"lat"`
	Lon     float64  `json:"lon"`
	Heading *float64 `json:"heading"`
	Acc     *float64 `json:"acc"`  // 원래 GPS 정확도(m)
	Est     bool     `json:"est"`  // 차가 바퀴·관성으로 보정한 위치
	AsOf    int64    `json:"asOf"` // GPS 시각(유닉스 초)
}

// Location은 차의 위치(차가 GPS·바퀴 회전·관성으로 보정한 값)와 방향을 JSON으로 돌려줍니다(인포테인먼트 필요).
func (cl *Client) Location() string {
	ctx, cancel := ctxSec(3)
	defer cancel()
	d, err := cl.v.GetState(ctx, vehicle.StateCategoryLocation)
	if err != nil {
		return errJSON(err)
	}
	l := locFrom(d)
	if l == nil {
		return errJSON(errors.New("위치 없음"))
	}
	out, _ := json.Marshal(l)
	return string(out)
}

func locFrom(d *carserver.VehicleData) *locJSON {
	ls := d.GetLocationState()
	if ls == nil {
		return nil
	}
	var j locJSON
	la, ok1 := ls.GetOptionalLatitude().(*carserver.LocationState_Latitude)
	lo, ok2 := ls.GetOptionalLongitude().(*carserver.LocationState_Longitude)
	if !ok1 || !ok2 || (la.Latitude == 0 && lo.Longitude == 0) {
		return nil
	}
	j.Lat, j.Lon = float64(la.Latitude), float64(lo.Longitude)
	if h, ok := ls.GetOptionalHeading().(*carserver.LocationState_Heading); ok {
		v := float64(h.Heading)
		j.Heading = &v
	}
	if a, ok := ls.GetOptionalGeoAccuracy().(*carserver.LocationState_GeoAccuracy); ok {
		v := float64(a.GeoAccuracy)
		j.Acc = &v
	}
	if e, ok := ls.GetOptionalEstimatedGpsValid().(*carserver.LocationState_EstimatedGpsValid); ok {
		j.Est = e.EstimatedGpsValid
	}
	if t, ok := ls.GetOptionalGpsAsOf().(*carserver.LocationState_GpsAsOf); ok {
		j.AsOf = int64(t.GpsAsOf)
	}
	return &j
}

func errJSON(err error) string {
	out, _ := json.Marshal(map[string]string{"err": err.Error()})
	return string(out)
}
