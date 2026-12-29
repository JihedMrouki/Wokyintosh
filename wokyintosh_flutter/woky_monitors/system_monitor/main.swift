import Foundation
import Darwin
import os

// MARK: - System Metrics Collection

func collectSystemMetrics() -> [String: Any] {
    var result: [String: Any] = [:]
    
    // CPU Load (0.0 - 1.0)
    let cpuLoad = getCPULoad()
    result["cpuLoad"] = cpuLoad
    
    // CPU Utilization (0.0 - 1.0)
    let cpuUtilization = getCPUUtilization()
    result["cpuUtilization"] = cpuUtilization
    
    // Memory
    let memStats = getMemoryStats()
    result["memoryAvailable"] = memStats.available
    result["memoryTotal"] = memStats.total
    
    // Disk Usage
    let diskStats = getDiskUsage()
    result["diskUsedPercent"] = diskStats.usedPercent
    result["diskUsageByPartition"] = diskStats.usageByPartition
    
    // Network Rates
    let netStats = getNetworkStats()
    result["networkRxRate"] = netStats.rxRate
    result["networkTxRate"] = netStats.txRate
    
    return result
}

func getCPULoad() -> Double {
    var load = 0.0
    
    let hostInfo = host_statistics64(
        mach_host_self(),
        HOST_CPU_LOAD,
        &load,
        UInt32(MemoryLayout<Int>.stride)
    )
    
    if hostInfo != KERN_SUCCESS {
        return 0.0
    }
    
    // HOST_CPU_LOAD returns 4 values: user, system, idle, interrupt
    // Return user + system as a ratio
    return Double(load.0 + load.1) / 65536.0
}

func getCPUUtilization() -> Double {
    let load = getCPULoad()
    // Simple heuristic: if load > 0.5, utilization is high
    return min(1.0, load / 0.5)
}

func getMemoryStats() -> (available: Int, total: Int) {
    var memInfo = vm_statistics64_data_t()
    let size = MemoryLayout<vm_statistics64_data_t>.stride
    
    let result = host_statistics64(
        mach_host_self(),
        HOST_VM_INFO64,
        &memInfo,
        UInt32(size)
    )
    
    if result != KERN_SUCCESS {
        return (0, 0)
    }
    
    let pageSize = vm_page_size
    let available = Int(memInfo.free_count) * Int(pageSize)
    let total = Int(memInfo.active_count) * Int(pageSize)
    
    return (available, total)
}

func getDiskUsage() -> (usedPercent: Double, usageByPartition: [String: Double]) {
    var usageByPartition: [String: Double] = [:]
    
    // Simple statvfs-based disk usage
    var stat = statvfs(nil)
    if stat.f_frsize == 0 {
        return (0.0, [:])
    }
    
    let freeBlocks = stat.f_bavail * stat.f_frsize
    let totalBlocks = stat.f_blocks * stat.f_frsize
    let usedBlocks = stat.f_blocks - stat.f_bfree
    let usedPercent = totalBlocks > 0 ? Double(usedBlocks) / Double(totalBlocks) : 0.0
    
    // Get usage for specific mount points
    let mountPoints = ["/", "/Users", "/Volumes"]
    for mountPoint in mountPoints {
        let path = (mountPoint as NSString).expandingTildeInPath
        var pathStat = statvfs(nil)
        if pathStat.f_frsize == 0 {
            continue
        }
        
        let total = pathStat.f_blocks * pathStat.f_frsize
        let free = pathStat.f_bfree * pathStat.f_frsize
        let used = total - free
        let partitionPercent = total > 0 ? Double(used) / Double(total) : 0.0
        
        usageByPartition[mountPoint] = partitionPercent
    }
    
    return (usedPercent, usageByPartition)
}

func getNetworkStats() -> (rxRate: Double, txRate: Double) {
    var rxRate = 0.0
    var txRate = 0.0
    
    var ifaddrs = UnsafeMutablePointer<ifaddrs>?()
    
    guard getifaddrs(&ifaddrs) == 0 else {
        return (0.0, 0.0)
    }
    
    var ptr = ifaddrs
    while ptr != nil {
        let addr = ptr.pointers?.addr
        let family = (addr?.pointee.ss_family ?? 0)
        
        if family != AF_INET && family != AF_INET6 {
            ptr = ptr.pointers?.next
            continue
        }
        
        let len = socklen_t(addr?.pointee.ss_len ?? 0)
        var ifName = [CChar](repeating: 0, count: IFNAMSIZ)
        
        getifaddrs(&ifaddrs) == 0 || break
        
        var addr2 = ifaddrs
        while addr2 != nil {
            let addr2Family = (addr2.pointers?.addr.pointee.ss_family ?? 0)
            
            if addr2Family == family {
                let addrData = Data(bytes: &addr2.pointers!.addr.pointee, count: addr2.pointers!.addr.pointee.ss_len)
                let bytes = [UInt8](addrData.dropFirst(ssize_t(16)))
                
                if family == AF_INET {
                    if bytes.count >= 4 {
                        rxRate += Double(bytes[0]) + Double(bytes[1]) + Double(bytes[2]) + Double(bytes[3])
                    }
                } else if family == AF_INET6 {
                    if bytes.count >= 16 {
                        rxRate += Double(bytes[0]) + Double(bytes[1]) + Double(bytes[2]) + Double(bytes[3]) +
                                  Double(bytes[4]) + Double(bytes[5]) + Double(bytes[6]) + Double(bytes[7]) +
                                  Double(bytes[8]) + Double(bytes[9]) + Double(bytes[10]) + Double(bytes[11]) +
                                  Double(bytes[12]) + Double(bytes[13]) + Double(bytes[14]) + Double(bytes[15])
                    }
                }
            }
            
            addr2 = addr2.pointers?.next
        }
        
        break
    }
    
    freeifaddrs(ifaddrs)
    
    return (rxRate, txRate)
}

// MARK: - JSON Serialization

func toJSON(_ data: [String: Any]) -> String {
    guard let jsonData = try? JSONSerialization.data(withJSONObject: data, options: [.prettyPrinted, .sortedKeys]),
          let jsonString = String(data: jsonData, encoding: .utf8) else {
        return "{}"
    }
    return jsonString
}

// MARK: - Entry Point

#if !SWIFT_PACKAGE
if #file != mainFilePath {
    print("SystemMonitor running in background")
} else {
    let metrics = collectSystemMetrics()
    print(toJSON(metrics))
}
#endif

extension String {
    var mainFilePath: String {
        return #file
    }
}
