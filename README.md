# 3DACT

Godot 4.8 第三人稱 3D 動作冒險的基礎架構。用 Godot 4.8 開啟此專案，直接按 Play（F5）即可移動、跳躍，並用軌道鏡頭在測試關卡裡繞行。

既有專案設定（Godot 4.8、Forward+、畫布縮放、Jolt Physics、Windows D3D12、multi-bounce occlusion）維持原樣。

## 操作

- **WASD** 或手把左搖桿：相對鏡頭方向移動
- **Shift** 或 LB：衝刺
- **Space** 或手把下方按鈕（A / Cross）：跳躍。含短暫離地寬限（coyote time）與落地前的跳躍預輸入（jump buffer）；放開跳躍鍵會縮短跳躍高度
- **滑鼠**：左右旋轉鏡頭，上下俯仰（有角度限制）
- **Esc**：釋放游標
- **點擊畫面**：重新鎖定游標

測試關卡裡有坡道、階梯、不同高度的平台，以及會擋住鏡頭的牆與矮廊。左側與右側另外放了這次新增的測試道具：

- **左側**：`VerticalPlatform`（上下移動）、`HorizontalPlatform`（左右移動）、`EdgePlatform`（站到邊緣會被推出去）
- **右側**：`Slope35`、`Slope50`（往上走會變慢）、`SlideStartPad` 接上 `Slope60` → `Slope42` → `Slope25`（超過 50° 開始往下滑，坡度回到 40° 以下才停）

## 移動平台

`scenes/world/moving_platform.tscn` 是可重複使用的 `AnimatableBody3D`。它在物理影格裡沿 `move_axis` 以等速往返，並打開 `sync_to_physics`。在 Jolt 底下，等速比正弦加減速更容易被 `CharacterBody3D` 穩穩帶著走：玩家站上去時，`move_and_slide()` 會加上平台速度，控制器自己的速度則保持相對平台，所以不會打滑或抖動。

在 Inspector 可調：`travel_distance`（全程距離）、`cycle_seconds`（一個來回的秒數）、`move_axis`、`platform_color`。

## 邊緣滑落

站在平面邊緣、身體中心已經懸空、但膠囊邊緣還扣著表面時，玩家會從角色中心向下打一條射線。射線沒打到腳邊的表面（平台下方更低的地板不算）時，就把人往懸空的方向推，直到掉下去。膠囊卡在方塊角落時，接觸法線會傾斜到大約 30°，所以 `ledge_max_slope_degrees`（預設 55°）只排除真正的陡坡，避免和滑行搶控制；緩坡、階梯中央與移動平台中央因為中心射線打得到地面，不會被推。

可調：`ledge_ray_start_height`、`ledge_ray_length`、`ledge_support_gap`、`ledge_push_speed`、`ledge_confirm_time`、`ledge_max_slope_degrees`。

## 坡度減速與下坡滑行

移動時會量測**沿移動方向的上坡角度**：

- **30° 以下**：速度 1.0 倍
- **30° 到 50°**：速度平滑下降，**50° 時為 0.3 倍**
- **表面坡度超過 50°**：改為往下坡滑。已經在滑時，要等到坡度 **低於 40°** 才恢復走路（遲滯）
- **滑行中仍可跳躍**，起跳會離開滑行狀態

`max_floor_degrees`（預設 75°）會寫進 `floor_max_angle`，所以 30°–50° 仍是可走的地面，超過 50° 的測試坡也不會被當成牆。可調：`full_speed_slope_degrees`、`min_speed_slope_degrees`、`min_slope_speed_scale`、`slide_start_degrees`、`slide_stop_degrees`、`slide_acceleration`、`slide_max_speed`。

## 資料夾

- `scenes/main`：主場景。包含程序化天空、方向光、測試關卡、玩家與操作提示
- `scenes/player`：玩家場景。`CharacterBody3D`、佔位膠囊、前方朝向標記、軌道鏡頭
- `scenes/levels`：關卡幾何。目前是 `test_arena.tscn`
- `scenes/ui`：畫面上的操作提示
- `scripts/player`：移動、跳躍、邊緣滑落、坡度減速與下坡滑行
- `scripts/camera`：滑鼠軌道鏡頭（`SpringArm3D`）
- `scripts/world` 與 `scenes/world`：可重複使用的移動平台

3D 物理層名稱：`world`（層 1）、`player`（層 2）、`actors`（層 3，預留給敵人與 NPC）。鏡頭的 `SpringArm3D` 只偵測 `world`，因此不會被玩家自己的膠囊擋住，也不會穿進地板或牆壁。

## 接下來可以加什麼

1. **角色模型與 AnimationTree**
   替換 `scenes/player/player.tscn` 裡的 `Visual/Model`。角色控制器不會旋轉整個 `CharacterBody3D`，只旋轉 `Model`，所以匯入的模型會跟著移動方向轉向。動畫可讀取 `get_horizontal_speed()`、`is_sprinting()`、`is_sliding()`、`get_locomotion_state()` 與 `get_facing_direction()`。`get_locomotion_state()` 在下坡滑行時會是 `SLIDING`。

2. **戰鬥與閃避**
   在 `scripts/player` 加上狀態機。攻擊、閃避或受擊時呼叫 `set_locomotion_enabled(false)`：重力仍會作用，水平速度則留給該狀態自己寫入，結束後再把移動打開。

3. **敵人**
   建議放在 `scenes/actors` 與 `scripts/actors`，碰撞層使用 `actors`。玩家目前只與 `world` 碰撞；需要和敵人互相阻擋時，把玩家的 collision mask 加上 `actors`。

4. **新關卡**
   新場景放在 `scenes/levels`，到 `scenes/main/main.tscn` 用它換掉 `TestArena` 即可。
