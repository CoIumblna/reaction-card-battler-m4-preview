# store/ — itch.io 发布材料（I2）

| 文件 | 说明 |
|---|---|
| `itch-store-page.md` | 商店页草稿：上传信息速查 / 一句话 / 正文 / 媒体清单 / 上传步骤 |
| `demo_60s.gif` | 60 秒演示 GIF（960×600，6 帧带字幕） |
| `promo_3min.mp4` | 3 分钟宣传片（180s，1280×720，H.264 + AAC，中文字幕烧录，原创合成配乐、无人声） |
| `promo_poster.png` | 宣传封面（1920×1080） |
| `screenshots/*.png` | 5 张 1280×800 截图 |

重新生成演示 GIF：

```bash
python tools/gen_demo_gif.py
```

重新生成 3 分钟宣传片与封面（中间产物写入 `logs/promo_video/`，需 ffmpeg 在 PATH）：

```bash
python tools/gen_promo_video.py
```

分镜脚本、数据口径与验证结果见 `docs/第三十一轮-宣传视频.md`。

## 还需要你做的

- 用你的 itch.io 账号上传（网页版 zip = `build/web/` 的内容；Windows zip = `build/windows/` 的内容）。
- 首次发布建议标题/副标题直接用 `itch-store-page.md` §1 的一句话。
