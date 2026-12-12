import Foundation

// Prefer a coherent foreground patch over a background-dominated median.
// Isolated near pixels are insufficient evidence of a palm.
enum HandDepthCluster {
    static func foreground(_ values:[Float])->Float? {
        let sorted=values.filter { $0.isFinite && $0>=0.18 && $0<=1.3 }.sorted()
        guard sorted.count>=7 else { return nil }
        for start in 0...(sorted.count-7) {
            var end=start
            while end<sorted.count && sorted[end]-sorted[start]<=0.06 { end+=1 }
            if end-start>=7 { return sorted[start+(end-start)/2] }
        }
        return nil
    }
}
