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

測試關卡裡有坡道、階梯、不同高度的平台，以及會擋住鏡頭的牆與矮廊，方便確認移動、跳躍與鏡頭防穿牆。

## 資料夾

- `scenes/main`：主場景。包含程序化天空、方向光、測試關卡、玩家與操作提示
- `scenes/player`：玩家場景。`CharacterBody3D`、佔位膠囊、前方朝向標記、軌道鏡頭
- `scenes/levels`：關卡幾何。目前是 `test_arena.tscn`
- `scenes/ui`：畫面上的操作提示
- `scripts/player`：移動與跳躍。之後的戰鬥、閃避、動畫狀態從這裡接上
- `scripts/camera`：滑鼠軌道鏡頭（`SpringArm3D`）

3D 物理層名稱：`world`（層 1）、`player`（層 2）、`actors`（層 3，預留給敵人與 NPC）。鏡頭的 `SpringArm3D` 只偵測 `world`，因此不會被玩家自己的膠囊擋住，也不會穿進地板或牆壁。

## 接下來可以加什麼

1. **角色模型與 AnimationTree**
   替換 `scenes/player/player.tscn` 裡的 `Visual/Model`。角色控制器不會旋轉整個 `CharacterBody3D`，只旋轉 `Model`，所以匯入的模型會跟著移動方向轉向。動畫可讀取 `get_horizontal_speed()`、`is_sprinting()`、`get_locomotion_state()` 與 `get_facing_direction()`。

2. **戰鬥與閃避**
   在 `scripts/player` 加上狀態機。攻擊、閃避或受擊時呼叫 `set_locomotion_enabled(false)`：重力仍會作用，水平速度則留給該狀態自己寫入，結束後再把移動打開。

3. **敵人**
   建議放在 `scenes/actors` 與 `scripts/actors`，碰撞層使用 `actors`。玩家目前只與 `world` 碰撞；需要和敵人互相阻擋時，把玩家的 collision mask 加上 `actors`。

4. **新關卡**
   新場景放在 `scenes/levels`，到 `scenes/main/main.tscn` 用它換掉 `TestArena` 即可。
