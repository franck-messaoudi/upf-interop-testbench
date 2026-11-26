#!/usr/bin/env python3
"""
================================================================================
OAI Multi-UE Traffic Generator with Poisson Distribution
================================================================================

This script generates realistic 5G network traffic patterns using:
- Poisson-distributed UE arrivals/departures
- Per-UE QoS flow configurations with different 5QI values
- Concurrent iperf3 and ICMP traffic generation
- Real-time metrics collection and reporting

Port → 5QI QoS Flow Mapping:
| Port | 5QI | Type        | GBR DL    | GBR UL    | Description          |
|------|-----|-------------|-----------|-----------|----------------------|
| 5200 | 1   | GBR         | 15 Mbps   | 512 Kbps  | Conversational Voice |
| 5201 | 2   | GBR         | 8 Mbps    | 8 Mbps    | Conversational Video |
| 5202 | 3   | GBR         | 25 Mbps   | 3 Mbps    | Real-time Gaming     |
| 5203 | 4   | GBR         | 10 Mbps   | 2 Mbps    | Non-conv Video       |
| 5204 | 65  | GBR         | 40 Mbps   | 10 Mbps   | Mission Critical     |
| 5205 | 66  | GBR         | 2 Mbps    | 2 Mbps    | Low Latency          |
| 5206 | 67  | GBR         | 20 Mbps   | 20 Mbps   | Mission Critical     |
| 5207 | 75  | GBR         | 50 Mbps   | 50 Mbps   | V2X                  |
| 5208 | 71  | GBR         | 2 Mbps    | 2 Mbps    | Live Uplink Stream   |
| 5209 | 72  | GBR         | 30 Mbps   | 10 Mbps   | Live Uplink Stream   |
| 5210 | 73  | GBR         | 50 Mbps   | 20 Mbps   | Live Uplink Stream   |
| 5211 | 74  | GBR         | 30 Mbps   | 100 Mbps  | Live Uplink Stream   |
| 5212 | 76  | GBR         | 8 Mbps    | 5 Mbps    | Live Uplink Stream   |
| ICMP | 5   | Non-GBR     | N/A       | N/A       | IMS Signaling        |

Author: UPF Interoperability Test Suite
================================================================================
"""

import subprocess
import threading
import time
import random
import json
import os
import signal
import sys
import argparse
from datetime import datetime
from dataclasses import dataclass, field
from typing import List, Dict, Optional, Tuple
from enum import Enum
import math

# ============================================================================
# Configuration
# ============================================================================

@dataclass
class QoSFlow:
    """Represents a QoS flow with its characteristics"""
    port: int
    qfi: int
    name: str
    gbr_dl_mbps: float
    gbr_ul_mbps: float
    mbr_dl_mbps: float
    mbr_ul_mbps: float
    flow_type: str  # 'gbr', 'non-gbr', 'delay-critical'

# Standard 5G QoS Flows mapped to ports
QOS_FLOWS = {
    5200: QoSFlow(5200, 1, "Conversational Voice", 15, 0.512, 20, 10, "gbr"),
    5201: QoSFlow(5201, 2, "Conversational Video", 8, 8, 25, 25, "gbr"),
    5202: QoSFlow(5202, 3, "Real-time Gaming", 25, 3, 80, 1000, "gbr"),
    5203: QoSFlow(5203, 4, "Non-conv Video", 10, 2, 12, 300, "gbr"),
    5204: QoSFlow(5204, 65, "Mission Critical Push", 40, 10, 50, 50, "gbr"),
    5205: QoSFlow(5205, 66, "Low Latency eMBB", 2, 2, 5, 5, "gbr"),
    5206: QoSFlow(5206, 67, "Mission Critical Data", 20, 20, 30, 100, "gbr"),
    5207: QoSFlow(5207, 75, "V2X Messages", 50, 50, 70, 200, "gbr"),
    5208: QoSFlow(5208, 71, "Live UL Stream Low", 2, 2, 10, 10, "gbr"),
    5209: QoSFlow(5209, 72, "Live UL Stream Med", 30, 10, 40, 50, "gbr"),
    5210: QoSFlow(5210, 73, "Live UL Stream High", 50, 20, 60, 100, "gbr"),
    5211: QoSFlow(5211, 74, "Live UL Stream Max", 30, 100, 50, 500, "gbr"),
    5212: QoSFlow(5212, 76, "Live UL Stream Basic", 8, 5, 10, 10, "gbr"),
}


# ============================================================================
# Predefined UE Policies (from your pcc_rules.yaml / policy_decision.yaml)
# ============================================================================
OAI_UE_POLICIES = {
    1: [5200, 5201, 5202, 5205, 5206, 5207, 5208],
    2: [5200, 5204, 5206],
    3: [5200],
    4: [5200, 5210],
    5: [5200, 5210, 5202, 5212],
    6: [5202, 5203, 5204, 5205, 5206],
    7: [5200],
    8: [5209, 5210, 5211, 5212],
    9: [5202, 5203, 5204, 5205, 5206, 5207, 5208],
    10: [5204, 5205, 5206, 5207, 5208, 5203],
    11: [5200, 5204, 5209],
    12: [5202, 5203],
    13: [5205, 5206, 5207],
    14: [5208],
    15: [5200, 5201, 5202, 5203],
    16: [5210, 5211],
    17: [5204, 5212],
    18: [5201],
    19: [5202, 5205, 5208, 5211],
    20: [5200, 5204, 5206, 5207, 5209],
    21: [5201, 5202, 5203],
    22: [5200, 5204, 5205],
    23: [5206, 5207],
    24: [5208, 5209],
    25: [5210, 5211, 5212],
    26: [5200],
    27: [5202, 5204],
    28: [5205, 5206, 5207],
    29: [5208],
    30: [5200, 5201],
    31: [5203, 5204, 5205],
    32: [5206],
    33: [5207, 5208, 5209],
    34: [5210],
    35: [5200, 5202, 5203],
    36: [5204, 5206],
    37: [5201, 5205],
    38: [5208, 5212],
    39: [5200],
    40: [5209, 5210],
    41: [5200, 5201, 5202],
    42: [5203],
    43: [5204, 5205],
    44: [5206, 5207, 5208],
    45: [5209],
    46: [5210, 5211],
    47: [5212],
    48: [5200, 5204],
    49: [5202, 5206],
    50: [5201, 5203, 5205],
    51: [5207],
    52: [5208, 5209],
    53: [5210],
    54: [5200, 5206, 5212],
    55: [5204],
    56: [5202, 5203],
    57: [5205, 5207],
    58: [5208],
    59: [5209, 5210],
    60: [5201],
    61: [5200, 5201],
    62: [5202],
    63: [5203, 5204],
    64: [5205],
    65: [5206, 5207],
    66: [5208],
    67: [5209, 5210],
    68: [5211],
    69: [5212],
    70: [5200, 5202, 5204],
    71: [5206],
    72: [5207, 5208],
    73: [5209],
    74: [5210, 5211],
    75: [5212],
    76: [5201, 5203],
    77: [5205],
    78: [5206, 5208],
    79: [5209],
    80: [5200, 5210],
    81: [5201],
    82: [5202, 5203],
    83: [5204],
    84: [5205, 5206],
    85: [5207],
    86: [5208, 5209],
    87: [5210],
    88: [5211, 5212],
    89: [5200],
    90: [5201, 5204],
    91: [5202],
    92: [5203, 5205],
    93: [5206],
    94: [5207, 5208],
    95: [5209],
    96: [5210, 5212],
    97: [5200, 5202],
    98: [5203],
    99: [5204, 5206],
    100: [5207, 5211],
    "default": [5200],
}


@dataclass
class UEProfile:
    """Defines a UE's traffic profile"""
    ue_id: int
    ports: List[int]  # QoS flow ports to use
    traffic_duration: float  # seconds
    arrival_time: float  # when UE joins (relative to start)
    departure_time: Optional[float] = None  # when UE leaves (None = stays until end)

@dataclass
class TrafficResult:
    """Results from a single traffic test"""
    ue_id: int
    test_type: str  # 'iperf' or 'ping'
    port: Optional[int]
    qfi: Optional[int]
    start_time: float
    end_time: float
    success: bool
    throughput_mbps: Optional[float] = None
    latency_ms: Optional[float] = None
    jitter_ms: Optional[float] = None
    packet_loss_pct: Optional[float] = None
    raw_output: str = ""

class TrafficState(Enum):
    IDLE = "idle"
    ACTIVE = "active"
    PAUSED = "paused"
    STOPPED = "stopped"

# ============================================================================
# Poisson Traffic Generator
# ============================================================================

class PoissonTrafficGenerator:
    """
    Generates traffic with Poisson-distributed arrivals and departures.
    
    The Poisson process models:
    - UE arrival times (λ_arrival = average UEs per second)
    - Traffic burst durations (exponentially distributed)
    - Inter-burst idle times (exponentially distributed)
    """
    
    def __init__(
        self,
        num_ues: int = 10,
        test_duration: float = 120.0,
        arrival_rate: float = 0.5,  # UEs per second on average
        mean_active_time: float = 30.0,  # average active period in seconds
        mean_idle_time: float = 10.0,  # average idle period in seconds
        compose_dir: str = ".",
        results_dir: str = "./results",
        client_container: str = "oai-ext-dn",
        bind_ip: str = "192.168.72.135",
        gnb_mode: str = "shared",  # "shared" (one global gNB) | "per-ue"
    ):
        self.num_ues = min(num_ues, 100)  # Max 100 UEs
        self.test_duration = test_duration
        self.arrival_rate = arrival_rate
        self.mean_active_time = mean_active_time
        self.mean_idle_time = mean_idle_time
        self.compose_dir = compose_dir
        self.results_dir = results_dir
        self.client_container = client_container
        self.bind_ip = bind_ip
        self.gnb_mode = gnb_mode
        
        # State tracking
        self.active_ues: Dict[int, Dict] = {}
        self.ue_profiles: Dict[int, UEProfile] = {}
        self.results: List[TrafficResult] = []
        self.processes: List[Tuple[int, str, subprocess.Popen]] = []
        self.running = False
        self.start_time = 0.0
        
        # Locks for thread safety
        self.lock = threading.Lock()
        self.results_lock = threading.Lock()
        
        # Create results directory
        os.makedirs(results_dir, exist_ok=True)
        
        # Assign random QoS profiles to UEs
        self._generate_ue_profiles()
    
    def _generate_ue_profiles(self):
        """Generate UE profiles with Poisson-distributed arrival times"""
        available_ports = list(QOS_FLOWS.keys())
        current_time = 0.0
        
        for ue_id in range(1, self.num_ues + 1):
            # Poisson arrival: exponential inter-arrival time
            if ue_id > 1:
                inter_arrival = random.expovariate(self.arrival_rate)
                current_time += inter_arrival
            
            # Assign ports from policy
            ports = OAI_UE_POLICIES.get(ue_id, OAI_UE_POLICIES["default"])

            # Random number of QoS flows (1-5)
            # num_flows = random.randint(1, min(5, len(available_ports)))
            # ports = random.sample(available_ports, num_flows)
            
            # Exponentially distributed active duration
            duration = random.expovariate(1.0 / self.mean_active_time)
            duration = max(10.0, min(duration, self.test_duration))  # Clamp
            
            self.ue_profiles[ue_id] = UEProfile(
                ue_id=ue_id,
                ports=sorted(ports),
                traffic_duration=duration,
                arrival_time=current_time,
            )
    
    def _poisson_traffic_pattern(self, ue_id: int) -> List[Tuple[float, float]]:
        """
        Generate Poisson-distributed on/off traffic pattern for a UE.
        Returns list of (start_offset, duration) tuples.
        """
        profile = self.ue_profiles[ue_id]
        total_duration = profile.traffic_duration
        patterns = []
        current = 0.0
        
        while current < total_duration:
            # Active period (exponential)
            active_time = random.expovariate(1.0 / self.mean_active_time)
            active_time = min(active_time, total_duration - current)
            
            if active_time > 2.0:  # Minimum 2 seconds
                patterns.append((current, active_time))
            
            current += active_time
            
            # Idle period (exponential)
            idle_time = random.expovariate(1.0 / self.mean_idle_time)
            current += idle_time
        
        return patterns
    
    def get_ue_ip(self, ue_id: int) -> Optional[str]:
        """Get the IP address of a UE container"""
        container_name = f"ue{ue_id}"
        cmd = [
            "docker", "exec", container_name,
            "ip", "-4", "addr", "show", "dev", "uesimtun0"
        ]
        try:
            output = subprocess.check_output(cmd, stderr=subprocess.DEVNULL, timeout=5).decode()
            for line in output.splitlines():
                if "inet " in line:
                    return line.strip().split()[1].split("/")[0]
        except (subprocess.CalledProcessError, subprocess.TimeoutExpired):
            return None
        return None
    
    def start_ue_container(self, ue_id: int) -> bool:
        """Start a UE container, plus its dedicated gNB in 'per-ue' mode.

        gnb_mode == 'shared' (default, original behaviour): a single gNB is
        assumed to be already running (started by run_interop_tests.sh via
        docker-compose-gnb.yaml); we only bring up docker-compose-ue${k}.yaml.

        gnb_mode == 'per-ue': each UE has its own gNB. We start
        docker-compose-gnb${k}.yaml first, wait until it is healthy
        (SCTP 38412 established with the AMF), then bring up
        docker-compose-ue${k}.yaml.
        """
        ue_compose = os.path.join(self.compose_dir, f"docker-compose-ue{ue_id}.yaml")
        if not os.path.exists(ue_compose):
            print(f"[ERROR] Compose file not found: {ue_compose}")
            return False

        try:
            # In per-UE mode, bring up the dedicated gNB first ------------
            if self.gnb_mode == "per-ue":
                gnb_compose = os.path.join(
                    self.compose_dir, f"docker-compose-gnb{ue_id}.yaml"
                )
                if not os.path.exists(gnb_compose):
                    print(f"[ERROR] Compose file not found: {gnb_compose}")
                    return False
                print(f"[{datetime.now().strftime('%H:%M:%S')}] starting gnb{ue_id} ...")
                subprocess.run(
                    ["docker", "compose", "-f", gnb_compose, "up", "-d"],
                    check=True, capture_output=True, timeout=30,
                )
                if not self._wait_healthy(f"gnb{ue_id}", timeout=30):
                    print(f"[ERROR] gnb{ue_id} did not become healthy")
                    return False

            # Start the UE container (both modes) -------------------------
            subprocess.run(
                ["docker", "compose", "-f", ue_compose, "up", "-d"],
                check=True,
                capture_output=True,
                timeout=30
            )
            # Wait for UE to get IP
            for _ in range(30):
                if self.get_ue_ip(ue_id):
                    return True
                time.sleep(1)
        except (subprocess.CalledProcessError, subprocess.TimeoutExpired) as e:
            print(f"[ERROR] Failed to start UE {ue_id}: {e}")
        return False
    
    def _wait_healthy(self, container: str, timeout: int = 30) -> bool:
        """Poll `docker inspect` until the container's health is 'healthy'."""
        deadline = time.time() + timeout
        while time.time() < deadline:
            try:
                out = subprocess.check_output(
                    ["docker", "inspect",
                     "--format={{.State.Health.Status}}", container],
                    stderr=subprocess.DEVNULL, timeout=5,
                ).decode().strip()
                if out == "healthy":
                    return True
            except (subprocess.CalledProcessError, subprocess.TimeoutExpired):
                pass
            time.sleep(1)
        return False
    
    def stop_ue_container(self, ue_id: int) -> bool:
        """Stop a UE container, plus its dedicated gNB in 'per-ue' mode.

        Teardown order in 'per-ue' mode is UE first, gNB second, so the
        PDU session is released cleanly via N2/N11 before the gNB
        disappears. In 'shared' mode (default), only the UE is torn
        down; the global gNB is left untouched.
        """
        ue_compose = os.path.join(self.compose_dir, f"docker-compose-ue{ue_id}.yaml")
        targets = [ue_compose]
        if self.gnb_mode == "per-ue":
            targets.append(
                os.path.join(self.compose_dir, f"docker-compose-gnb{ue_id}.yaml")
            )

        ok = True
        for compose_file in targets:
            try:
                subprocess.run(
                    ["docker", "compose", "-f", compose_file, "down", "-t", "5"],
                    check=True, capture_output=True, timeout=30,
                )
            except (subprocess.CalledProcessError, subprocess.TimeoutExpired) as e:
                print(f"[WARN] teardown of {compose_file} failed: {e}")
                ok = False
        return ok
    
    def start_iperf_server(self, ue_id: int, ue_ip: str, port: int) -> bool:
        """Start iperf3 server inside UE container"""
        container_name = f"ue{ue_id}"
        cmd = [
            "docker", "exec", "-d", container_name,
            "iperf3", "-s", "-p", str(port), "-B", ue_ip
        ]
        try:
            subprocess.run(cmd, check=True, capture_output=True, timeout=10)
            # Wait until server is listening
            for _ in range(5):
                output = subprocess.run(
                    ["docker", "exec", container_name, "netstat", "-tuln"],
                    capture_output=True,
                    text=True
                ).stdout
                if f":{port} " in output:
                    return True
                time.sleep(1)
        except (subprocess.CalledProcessError, subprocess.TimeoutExpired):
            return False
        return False

    def run_iperf_client(self, ue_id: int, ue_ip: str, port: int, duration: float) -> TrafficResult:
        """Run iperf3 client and collect results"""
        qos_flow = QOS_FLOWS.get(port)
        output_file = os.path.join(
            self.results_dir,
            f"ue_{ue_id}_port{port}_qfi{qos_flow.qfi if qos_flow else 0}_{int(time.time())}.json"
        )
        
        cmd = [
            "docker", "exec", self.client_container,
            "iperf3",
            "-t", str(int(duration)),
            "-c", ue_ip,
            "-p", str(port),
            "-B", self.bind_ip,
            "--json"
        ]
        
        start_time = time.time()
        result = TrafficResult(
            ue_id=ue_id,
            test_type="iperf",
            port=port,
            qfi=qos_flow.qfi if qos_flow else None,
            start_time=start_time,
            end_time=start_time,
            success=False
        )
        
        try:
            proc = subprocess.run(
                cmd,
                capture_output=True,
                timeout=duration + 30,
                text=True
            )
            result.end_time = time.time()
            result.raw_output = proc.stdout
            
            # Save raw output
            with open(output_file, 'w') as f:
                f.write(proc.stdout)
            
            # Parse JSON results
            try:
                data = json.loads(proc.stdout)
                if "end" in data:
                    end_data = data["end"]
                    if "sum_received" in end_data:
                        result.throughput_mbps = end_data["sum_received"]["bits_per_second"] / 1_000_000
                    elif "sum" in end_data:
                        result.throughput_mbps = end_data["sum"]["bits_per_second"] / 1_000_000
                    result.success = True
            except json.JSONDecodeError:
                pass
                
        except (subprocess.CalledProcessError, subprocess.TimeoutExpired) as e:
            result.end_time = time.time()
            result.raw_output = str(e)
        
        return result
    
    def run_ping_test(self, ue_id: int, ue_ip: str, duration: float) -> TrafficResult:
        """Run ping test and collect latency metrics"""
        output_file = os.path.join(
            self.results_dir,
            f"ue_{ue_id}_ping_{int(time.time())}.txt"
        )
        
        count = int(duration)
        cmd = [
            "docker", "exec", self.client_container,
            "ping", "-c", str(count), "-i", "1", ue_ip
        ]
        
        start_time = time.time()
        result = TrafficResult(ue_id=ue_id, test_type="ping", port=None, qfi=5, start_time=start_time, end_time=start_time, success=False)

        # def parse_float(s):
        #     return float(s.replace("ms", "").strip())
        def parse_float_safe(s: str) -> Optional[float]:
            try:
                # Take only the first part before any comma or space
                s_clean = s.split(",")[0].replace("ms", "").strip()
                return float(s_clean)
            except (ValueError, IndexError):
                return None

        try:
            proc = subprocess.run(
                cmd,
                capture_output=True,
                timeout=duration + 30,
                text=True
            )
            result.end_time = time.time()
            result.raw_output = proc.stdout
            
            # Save raw output
            with open(output_file, 'w') as f:
                f.write(proc.stdout)
            
            # Parse ping statistics
            for line in proc.stdout.splitlines():
                if "rtt min/avg/max" in line or "round-trip" in line:
                    # Parse: rtt min/avg/max/mdev = 0.123/0.456/0.789/0.111 ms
                    parts = line.split("=")[-1].strip().split("/")
                    if len(parts) >= 2:
                        # result.latency_ms = parse_float(parts[1])
                        # result.jitter_ms = parse_float(parts[3]) if len(parts) > 3 else None
                        # result.success = True
                        result.latency_ms = parse_float_safe(parts[1])
                        result.jitter_ms = parse_float_safe(parts[3]) if len(parts) > 3 else None
                        result.success = True
                elif "packet loss" in line:
                    # Parse: 10 packets transmitted, 10 received, 0% packet loss
                    import re
                    match = re.search(r'(\d+(?:\.\d+)?)%\s*packet loss', line)
                    if match:
                        result.packet_loss_pct = float(match.group(1))
                        
        except (subprocess.CalledProcessError, subprocess.TimeoutExpired) as e:
            result.end_time = time.time()
            result.raw_output = str(e)
        
        return result
    
    def _ue_traffic_worker(self, ue_id: int):
        """Worker thread for managing traffic for a single UE"""
        profile = self.ue_profiles[ue_id]
        
        # Wait for arrival time
        wait_time = profile.arrival_time - (time.time() - self.start_time)
        if wait_time > 0:
            time.sleep(wait_time)
        
        if not self.running:
            return
        
        print(f"[{datetime.now().strftime('%H:%M:%S')}] UE {ue_id} arriving - Ports: {profile.ports}")
        
        # Start UE container
        if not self.start_ue_container(ue_id):
            print(f"[ERROR] UE {ue_id} failed to start")
            return
        
        ue_ip = self.get_ue_ip(ue_id)
        if not ue_ip:
            print(f"[ERROR] UE {ue_id} has no IP address")
            return
        
        print(f"[{datetime.now().strftime('%H:%M:%S')}] UE {ue_id} connected - IP: {ue_ip}")
        
        with self.lock:
            self.active_ues[ue_id] = {
                "ip": ue_ip,
                "state": TrafficState.ACTIVE,
                "start_time": time.time()
            }
        
        # Start iperf3 servers for each port
        for port in profile.ports:
            if not self.start_iperf_server(ue_id, ue_ip, port):
                print(f"[ERROR] iperf server failed on UE {ue_id} port {port}")
        time.sleep(1)  # Let servers start
        
        # Generate Poisson traffic pattern
        traffic_patterns = self._poisson_traffic_pattern(ue_id)
        
        for start_offset, duration in traffic_patterns:
            if not self.running:
                break
            
            # Wait for burst start
            wait = start_offset - (time.time() - self.active_ues[ue_id]["start_time"])
            if wait > 0:
                time.sleep(wait)
            
            if not self.running:
                break
            
            print(f"[{datetime.now().strftime('%H:%M:%S')}] UE {ue_id} starting traffic burst ({duration:.1f}s)")
            
            # Start parallel iperf3 tests for each port
            threads = []
            
            # iperf3 tests
            for port in profile.ports:
                t = threading.Thread(
                    target=self._run_and_collect_iperf,
                    args=(ue_id, ue_ip, port, duration)
                )
                t.start()
                threads.append(t)
            
            # Ping test
            ping_thread = threading.Thread(
                target=self._run_and_collect_ping,
                args=(ue_id, ue_ip, duration)
            )
            ping_thread.start()
            threads.append(ping_thread)
            
            # Wait for all tests to complete
            for t in threads:
                t.join()
            
            print(f"[{datetime.now().strftime('%H:%M:%S')}] UE {ue_id} traffic burst complete")
        
        # Cleanup
        with self.lock:
            if ue_id in self.active_ues:
                self.active_ues[ue_id]["state"] = TrafficState.STOPPED
        
        print(f"[{datetime.now().strftime('%H:%M:%S')}] UE {ue_id} departing")
        self.stop_ue_container(ue_id)
    
    def _run_and_collect_iperf(self, ue_id: int, ue_ip: str, port: int, duration: float):
        """Run iperf3 test and collect results"""
        result = self.run_iperf_client(ue_id, ue_ip, port, duration)
        with self.results_lock:
            self.results.append(result)
        
        qos = QOS_FLOWS.get(port)
        status = "✓" if result.success else "✗"
        throughput = f"{result.throughput_mbps:.2f} Mbps" if result.throughput_mbps else "N/A"
        expected = f"(GBR: {qos.gbr_dl_mbps} Mbps)" if qos else ""
        print(f"  [{status}] UE {ue_id} Port {port} (5QI={qos.qfi if qos else '?'}): {throughput} {expected}")
    
    def _run_and_collect_ping(self, ue_id: int, ue_ip: str, duration: float):
        """Run ping test and collect results"""
        result = self.run_ping_test(ue_id, ue_ip, duration)
        with self.results_lock:
            self.results.append(result)
        
        status = "✓" if result.success else "✗"
        latency = f"{result.latency_ms:.2f} ms" if result.latency_ms else "N/A"
        loss = f"{result.packet_loss_pct:.1f}% loss" if result.packet_loss_pct is not None else ""
        print(f"  [{status}] UE {ue_id} ICMP: {latency} {loss}")
    
    def run(self):
        """Start the traffic generation"""
        print("=" * 80)
        print("OAI Multi-UE Poisson Traffic Generator")
        print("=" * 80)
        print(f"Number of UEs: {self.num_ues}")
        print(f"Test Duration: {self.test_duration}s")
        print(f"Arrival Rate: {self.arrival_rate} UEs/second (λ)")
        print(f"Mean Active Time: {self.mean_active_time}s")
        print(f"Mean Idle Time: {self.mean_idle_time}s")
        print("=" * 80)
        
        print("\nUE Profiles:")
        for ue_id, profile in self.ue_profiles.items():
            flows = [f"{p}(5QI={QOS_FLOWS[p].qfi})" for p in profile.ports]
            print(f"  UE {ue_id}: Arrives at T+{profile.arrival_time:.1f}s, "
                  f"Duration: {profile.traffic_duration:.1f}s, Flows: {', '.join(flows)}")
        
        print("\n" + "=" * 80)
        print("Starting traffic generation...")
        print("=" * 80 + "\n")
        
        self.running = True
        self.start_time = time.time()
        
        # Start worker threads for each UE
        threads = []
        for ue_id in range(1, self.num_ues + 1):
            t = threading.Thread(target=self._ue_traffic_worker, args=(ue_id,))
            t.start()
            threads.append(t)
        
        # Wait for all threads to complete or timeout
        try:
            end_time = self.start_time + self.test_duration + 60  # Extra buffer
            while time.time() < end_time and any(t.is_alive() for t in threads):
                time.sleep(1)
        except KeyboardInterrupt:
            print("\n[INTERRUPTED] Stopping traffic generation...")
            self.running = False
        
        # Wait for cleanup
        for t in threads:
            t.join(timeout=10)
        
        # Generate report
        self._generate_report()
    
    def _generate_report(self):
        """Generate summary report of all tests"""
        print("\n" + "=" * 80)
        print("TRAFFIC GENERATION REPORT")
        print("=" * 80)
        
        # Aggregate by UE
        ue_results: Dict[int, Dict] = {}
        for result in self.results:
            if result.ue_id not in ue_results:
                ue_results[result.ue_id] = {"iperf": [], "ping": []}
            
            if result.test_type == "iperf":
                ue_results[result.ue_id]["iperf"].append(result)
            else:
                ue_results[result.ue_id]["ping"].append(result)
        
        total_tests = 0
        passed_tests = 0
        
        for ue_id in sorted(ue_results.keys()):
            data = ue_results[ue_id]
            print(f"\nUE {ue_id}:")
            
            # iperf3 results
            for result in data["iperf"]:
                total_tests += 1
                status = "PASS" if result.success else "FAIL"
                if result.success:
                    passed_tests += 1
                throughput = f"{result.throughput_mbps:.2f} Mbps" if result.throughput_mbps else "N/A"
                qos = QOS_FLOWS.get(result.port)
                expected = f"(Expected GBR: {qos.gbr_dl_mbps} Mbps)" if qos else ""
                print(f"  [iperf3] Port {result.port} (5QI={result.qfi}): {status} - {throughput} {expected}")
            
            # Ping results
            for result in data["ping"]:
                total_tests += 1
                status = "PASS" if result.success else "FAIL"
                if result.success:
                    passed_tests += 1
                latency = f"{result.latency_ms:.2f} ms" if result.latency_ms else "N/A"
                loss = f", {result.packet_loss_pct:.1f}% loss" if result.packet_loss_pct is not None else ""
                print(f"  [ICMP]   Latency: {status} - {latency}{loss}")
        
        print("\n" + "-" * 80)
        print(f"TOTAL: {passed_tests}/{total_tests} tests passed "
              f"({100*passed_tests/total_tests:.1f}%)" if total_tests > 0 else "No tests run")
        print("=" * 80)
        
        # Save JSON report
        report = {
            "timestamp": datetime.now().isoformat(),
            "config": {
                "num_ues": self.num_ues,
                "test_duration": self.test_duration,
                "arrival_rate": self.arrival_rate,
                "mean_active_time": self.mean_active_time,
                "mean_idle_time": self.mean_idle_time,
            },
            "summary": {
                "total_tests": total_tests,
                "passed_tests": passed_tests,
                "pass_rate": 100*passed_tests/total_tests if total_tests > 0 else 0,
            },
            "results": [
                {
                    "ue_id": r.ue_id,
                    "test_type": r.test_type,
                    "port": r.port,
                    "qfi": r.qfi,
                    "success": r.success,
                    "throughput_mbps": r.throughput_mbps,
                    "latency_ms": r.latency_ms,
                    "jitter_ms": r.jitter_ms,
                    "packet_loss_pct": r.packet_loss_pct,
                    "duration": r.end_time - r.start_time,
                }
                for r in self.results
            ]
        }
        
        report_file = os.path.join(self.results_dir, f"traffic_report_{int(time.time())}.json")
        with open(report_file, 'w') as f:
            json.dump(report, f, indent=2)
        print(f"\nReport saved to: {report_file}")

# ============================================================================
# Main
# ============================================================================

def main():
    parser = argparse.ArgumentParser(
        description="OAI Multi-UE Poisson Traffic Generator",
        formatter_class=argparse.RawDescriptionHelpFormatter,
        epilog="""
Examples:
  # Basic test with 5 UEs for 60 seconds
  python oai_multi_ue_traffic.py -n 5 -d 60

  # Stress test with 50 UEs, fast arrivals
  python oai_multi_ue_traffic.py -n 50 -d 300 --arrival-rate 2.0

  # Bursty traffic pattern
  python oai_multi_ue_traffic.py -n 10 --mean-active 10 --mean-idle 20
        """
    )
    
    parser.add_argument("-n", "--num-ues", type=int, default=10,
                        help="Number of UEs (1-100, default: 10)")
    parser.add_argument("-d", "--duration", type=float, default=120.0,
                        help="Test duration in seconds (default: 120)")
    parser.add_argument("--arrival-rate", type=float, default=0.5,
                        help="Average UE arrivals per second (default: 0.5)")
    parser.add_argument("--mean-active", type=float, default=30.0,
                        help="Mean active traffic time in seconds (default: 30)")
    parser.add_argument("--mean-idle", type=float, default=10.0,
                        help="Mean idle time between bursts (default: 10)")
    parser.add_argument("--compose-dir", type=str, default=".",
                        help="Directory containing docker-compose-ueN.yaml files "
                             "(and docker-compose-gnbN.yaml files when --gnb-mode=per-ue)")
    parser.add_argument("--results-dir", type=str, default="./results",
                        help="Directory to store results")
    parser.add_argument("--client", type=str, default="oai-ext-dn",
                        help="Client container name (default: oai-ext-dn)")
    parser.add_argument("--bind-ip", type=str, default="192.168.72.135",
                        help="Client bind IP address")
    parser.add_argument("--gnb-mode", choices=["shared", "per-ue"], default="shared",
                        help="gNB topology: 'shared' (default; one global gNB "
                             "started externally for all UEs) or 'per-ue' "
                             "(this script starts docker-compose-gnb${k}.yaml "
                             "before each UE)")
    
    args = parser.parse_args()
    
    generator = PoissonTrafficGenerator(
        num_ues=args.num_ues,
        test_duration=args.duration,
        arrival_rate=args.arrival_rate,
        mean_active_time=args.mean_active,
        mean_idle_time=args.mean_idle,
        compose_dir=args.compose_dir,
        results_dir=args.results_dir,
        client_container=args.client,
        bind_ip=args.bind_ip,
        gnb_mode=args.gnb_mode,
    )
    
    generator.run()

if __name__ == "__main__":
    main()
