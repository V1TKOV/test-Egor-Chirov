import Foundation

// Unit-square-to-quad projective mapping, shared by the live compositor and tests.
enum MediaProjection {
    struct Point { let x:Double;let y:Double }
    struct Transform {
        let a:Double,b:Double,c:Double,d:Double,e:Double,f:Double,g:Double,h:Double
        func point(_ u:Double,_ v:Double)->Point {
            let w=g*u+h*v+1
            return Point(x:(a*u+b*v+c)/w,y:(d*u+e*v+f)/w)
        }
    }
    static func affine(_ quad:[Point])->Transform? {
        guard quad.count==4,quad.allSatisfy({$0.x.isFinite && $0.y.isFinite}) else { return nil }
        let a=quad[1].x-quad[0].x,b=quad[3].x-quad[0].x
        let d=quad[1].y-quad[0].y,e=quad[3].y-quad[0].y
        guard abs(a*e-b*d)>1e-8 else { return nil }
        return Transform(a:a,b:b,c:quad[0].x,d:d,e:e,f:quad[0].y,g:0,h:0)
    }
    static func transform(_ quad:[Point])->Transform? {
        guard quad.count==4,quad.allSatisfy({$0.x.isFinite && $0.y.isFinite}) else { return nil }
        let uv=[(0.0,0.0),(1.0,0.0),(1.0,1.0),(0.0,1.0)]
        var matrix=Array(repeating:Array(repeating:0.0,count:9),count:8)
        for i in 0..<4 {
            let (u,v)=uv[i],p=quad[i]
            matrix[i*2]=[u,v,1,0,0,0,-p.x*u,-p.x*v,p.x]
            matrix[i*2+1]=[0,0,0,u,v,1,-p.y*u,-p.y*v,p.y]
        }
        for column in 0..<8 {
            let pivot=(column..<8).max(by:{abs(matrix[$0][column])<abs(matrix[$1][column])})!
            guard abs(matrix[pivot][column])>1e-9 else { return nil }
            if pivot != column { matrix.swapAt(pivot,column) }
            let value=matrix[column][column]
            for j in column...8 { matrix[column][j] /= value }
            for row in 0..<8 where row != column {
                let factor=matrix[row][column]
                for j in column...8 { matrix[row][j] -= factor*matrix[column][j] }
            }
        }
        let r=matrix.map{$0[8]}
        return Transform(a:r[0],b:r[1],c:r[2],d:r[3],e:r[4],f:r[5],g:r[6],h:r[7])
    }
}
