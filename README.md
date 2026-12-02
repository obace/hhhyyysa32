# hhhyyysa32

面向 Debian / Ubuntu VPS 的一键初始化脚本，针对 **Hysteria 2 (QUIC/UDP)** 节点场景进行了优化。

## 一键运行

```bash
bash <(curl -fsSL https://raw.githubusercontent.com/obace/hhhyyysa32/main/setup.sh)
```

### 可选参数

- `--reboot`：执行完成后自动重启（默认不强制断开 SSH，仅在需要时提示重启）
- `--no-swap`：跳过创建 1GB Swap

```bash
bash <(curl -fsSL https://raw.githubusercontent.com/obace/hhhyyysa32/main/setup.sh) --reboot
```

## 脚本内容与优化说明

1. **非交互式系统更新与常用工具安装**：自动配置 `DEBIAN_FRONTEND=noninteractive`，避免 `apt` 升级弹窗阻塞；移除容易在云主机/容器内核上报错中断的 `linux-headers` 安装。
2. **容器兼容的 1GB Swap**：优先使用 `fallocate`（失败回退 `dd`），具备幂等检查；若在无权限的容器环境中会自动跳过而不中断脚本。
3. **BBR + FQ + Hysteria 2 (UDP) 内核调优**（写入 `/etc/sysctl.d/99-zz-hy2-bbr.conf`）：
   - `net.core.default_qdisc = fq` 与 `net.ipv4.tcp_congestion_control = bbr`：启用 BBR，同时 `fq` 利于 QUIC/hy2 的平滑发包（pacing）。
   - `net.core.rmem_max = 16777216` / `net.core.wmem_max = 16777216`：提高 UDP 收发缓冲区上限至 16MB，解决 `quic-go` 常见的 receive buffer 不足警告与高带宽丢包断流问题。
   - `vm.swappiness = 10`：降低换出到 Swap 的倾向，减少代理进程延迟抖动。
