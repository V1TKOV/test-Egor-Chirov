import Foundation
let open=PanelPlacement.find(camera:matrix_identity_float4x4,width:0.72,height:0.48,distance:1.15,blocked:{_,_ in false})!
precondition(abs(open.columns.3.y-0.12)<0.001)
let wall=PanelPlacement.find(camera:matrix_identity_float4x4,width:0.72,height:0.48,distance:1.15,blocked:{_,target in target.z < -0.8})!
precondition(wall.columns.3.z > -0.75,"Panel must stay in front of the wall")
let handle=PanelPlacement.find(camera:matrix_identity_float4x4,width:0.48,height:0.28,distance:0.85,blocked:{_,target in target.y < -0.04})!
precondition(handle.columns.3.y>0.2,"Free panel face alone is insufficient; bottom handle also needs space")
precondition(PanelPlacement.find(camera:matrix_identity_float4x4,width:0.72,height:0.48,distance:1.15,blocked:{_,_ in true})==nil)
precondition(MeshDepthPolicy.confirms(face:0.5,observed:1.5)==false,"Stale hand surface is disproved by a deeper current observation")
precondition(MeshDepthPolicy.confirms(face:1.5,observed:0.5)==nil,"A hand in front must not delete the wall behind it")
precondition(MeshDepthPolicy.confirms(face:1.5,observed:1.52)==true)
print("Placement/depth: clear space, wall clearance, accessible handle and stale geometry rejection passed")
