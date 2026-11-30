const dbRef = db.getSiblingDB("store");
const docs = dbRef.product_reviews.find({}).toArray();
print("reseñas_activas=" + docs.length);
const scratch = dbRef.qa_995_restore_reviews;
scratch.drop();
if (docs.length > 0) {
  scratch.insertMany(docs);
}
print("reseñas_restoradas=" + scratch.countDocuments({}));
print("activas_intactas=" + dbRef.product_reviews.countDocuments({}));
scratch.drop();
print("coleccion_temporal_eliminada=" + (dbRef.getCollectionNames().indexOf("qa_995_restore_reviews") === -1));
